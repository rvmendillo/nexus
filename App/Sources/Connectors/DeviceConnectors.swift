import Foundation
import Contacts
import EventKit
import Photos
import HealthKit
import MediaPlayer
import CoreLocation
import CoreMotion
import Vision
import UIKit
import NexusKit

enum ConnectorError: LocalizedError {
    case denied(String)
    case unavailable(String)
    var errorDescription: String? {
        switch self {
        case .denied(let what): return "NEXUS doesn't have permission to read \(what). You can allow it in Settings › Privacy & Security."
        case .unavailable(let what): return "\(what) isn't available on this device."
        }
    }
}

/// Reads on-device data the user authorizes. Every record has a stable identity, so syncing again
/// updates existing records instead of duplicating them.
enum DeviceConnectors {
    static func contacts() async throws -> [Item] {
        let store = CNContactStore()
        let granted = try await store.requestAccess(for: .contacts)
        guard granted else { throw ConnectorError.denied("Contacts") }
        let keys: [CNKeyDescriptor] = [CNContactGivenNameKey, CNContactFamilyNameKey, CNContactOrganizationNameKey, CNContactJobTitleKey,
                                       CNContactBirthdayKey, CNContactPhoneNumbersKey, CNContactEmailAddressesKey, CNContactNicknameKey] as [CNKeyDescriptor]
        return try await Task.detached {
            var items: [Item] = []
            try store.enumerateContacts(with: CNContactFetchRequest(keysToFetch: keys)) { c, _ in
                let name = [c.givenName, c.familyName].filter { !$0.isEmpty }.joined(separator: " ")
                guard !name.isEmpty else { return }
                let details = [c.jobTitle, c.organizationName].filter { !$0.isEmpty }.joined(separator: " at ")
                var meta: [String: String] = ["phones": String(c.phoneNumbers.count), "emails": String(c.emailAddresses.count)]
                if let b = c.birthday, let m = b.month, let d = b.day { meta["birthday"] = String(format: "%02d-%02d", m, d) }
                if !c.nickname.isEmpty { meta["nickname"] = c.nickname }
                items.append(Item(source: .contacts, kind: .contact, timestamp: nil, title: name, body: details.isEmpty ? nil : details,
                                  counterpart: name, meta: meta, identity: ["contact", c.identifier]))
            }
            return items
        }.value
    }

    static func calendar() async throws -> [Item] {
        let store = EKEventStore()
        guard try await store.requestFullAccessToEvents() else { throw ConnectorError.denied("Calendar") }
        let start = Calendar.current.date(byAdding: .year, value: -3, to: Date())!
        let end = Calendar.current.date(byAdding: .month, value: 6, to: Date())!
        var items: [Item] = []
        var cursor = start
        while cursor < end {
            let next = min(end, Calendar.current.date(byAdding: .month, value: 6, to: cursor)!)
            let predicate = store.predicateForEvents(withStart: cursor, end: next, calendars: nil)
            for e in store.events(matching: predicate) {
                guard let title = e.title, !title.isEmpty else { continue }
                items.append(Item(source: .calendar, kind: .event, timestamp: e.startDate.timeIntervalSince1970, title: title,
                                  body: e.notes.map { String($0.prefix(1_000)) }, isSelf: true, counterpart: e.location,
                                  category: e.calendar.title, value: e.endDate.timeIntervalSince(e.startDate) / 60,
                                  identity: ["ek-event", e.calendarItemIdentifier, String(e.startDate.timeIntervalSince1970)]))
            }
            cursor = next
        }
        return items
    }

    static func reminders() async throws -> [Item] {
        let store = EKEventStore()
        guard try await store.requestFullAccessToReminders() else { throw ConnectorError.denied("Reminders") }
        let predicate = store.predicateForReminders(in: nil)
        let reminders: [EKReminder] = await withCheckedContinuation { cont in store.fetchReminders(matching: predicate) { cont.resume(returning: $0 ?? []) } }
        return reminders.compactMap { r in
            guard let title = r.title, !title.isEmpty else { return nil }
            let ts = (r.dueDateComponents?.date ?? r.creationDate ?? r.completionDate)?.timeIntervalSince1970
            return Item(source: .reminders, kind: .reminder, timestamp: ts, title: title, body: r.notes, isSelf: true,
                        category: r.calendar.title, value: r.isCompleted ? 1 : 0, identity: ["ek-reminder", r.calendarItemIdentifier])
        }
    }

    static func photos(limit: Int = 30_000, analyze: Int = 250, progress: @escaping (String) -> Void) async throws -> [Item] {
        let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        guard status == .authorized || status == .limited else { throw ConnectorError.denied("Photos") }
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        options.fetchLimit = limit
        let assets = PHAsset.fetchAssets(with: options)
        var items: [Item] = []
        var labelsForAsset: [String: [String]] = [:]
        // Vision labels for the most recent photos become interest signals (food, beach, dog, concert…).
        let manager = PHImageManager.default()
        let req = PHImageRequestOptions()
        req.isSynchronous = false
        req.deliveryMode = .fastFormat
        req.isNetworkAccessAllowed = false
        var analyzed = 0
        for i in 0..<min(assets.count, limit) {
            let a = assets.object(at: i)
            if a.mediaType == .image && analyzed < analyze {
                analyzed += 1
                if analyzed % 25 == 0 { progress("Looking at photos \(analyzed)/\(analyze)") }
                let image: UIImage? = await withCheckedContinuation { cont in
                    var resumed = false
                    manager.requestImage(for: a, targetSize: CGSize(width: 384, height: 384), contentMode: .aspectFit, options: req) { img, info in
                        let degraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
                        if !resumed && (!degraded || img == nil) { resumed = true; cont.resume(returning: img) }
                    }
                }
                if let cg = image?.cgImage {
                    let request = VNClassifyImageRequest()
                    try? VNImageRequestHandler(cgImage: cg).perform([request])
                    labelsForAsset[a.localIdentifier] = (request.results ?? []).filter { $0.confidence > 0.4 }.prefix(6).map { $0.identifier.replacingOccurrences(of: "_", with: " ") }
                }
            }
            let labels = labelsForAsset[a.localIdentifier] ?? []
            items.append(Item(source: .photos, kind: .media, timestamp: a.creationDate?.timeIntervalSince1970,
                              title: a.mediaType == .video ? "Video" : (a.isFavorite ? "Favourite photo" : "Photo"),
                              body: labels.isEmpty ? nil : labels.joined(separator: ", "), isSelf: true,
                              category: a.mediaType == .video ? "video" : "photo", value: a.mediaType == .video ? a.duration : nil,
                              lat: a.location?.coordinate.latitude, lon: a.location?.coordinate.longitude,
                              identity: ["phasset", a.localIdentifier]))
        }
        return items
    }

    static func health() async throws -> [Item] {
        guard HKHealthStore.isHealthDataAvailable() else { throw ConnectorError.unavailable("Health") }
        let store = HKHealthStore()
        let quantities: [(HKQuantityTypeIdentifier, String, HKUnit, Bool)] = [
            (.stepCount, "Steps", .count(), true),
            (.activeEnergyBurned, "Active energy (kcal)", .kilocalorie(), true),
            (.appleExerciseTime, "Exercise minutes", .minute(), true),
            (.distanceWalkingRunning, "Distance (km)", .meterUnit(with: .kilo), true),
            (.restingHeartRate, "Resting heart rate", HKUnit.count().unitDivided(by: .minute()), false),
            (.heartRateVariabilitySDNN, "Heart rate variability", .secondUnit(with: .milli), false)
        ]
        var read: Set<HKObjectType> = Set(quantities.compactMap { HKObjectType.quantityType(forIdentifier: $0.0) })
        read.insert(HKObjectType.workoutType())
        if let sleep = HKObjectType.categoryType(forIdentifier: .sleepAnalysis) { read.insert(sleep) }
        if let mindful = HKObjectType.categoryType(forIdentifier: .mindfulSession) { read.insert(mindful) }
        do { try await store.requestAuthorization(toShare: [], read: read) } catch { throw ConnectorError.unavailable("Health access (this build may not include the HealthKit entitlement)") }

        var items: [Item] = []
        let cal = Calendar.current
        let end = Date()
        let start = cal.date(byAdding: .day, value: -730, to: cal.startOfDay(for: end))!
        let dayFormatter = DateFormatter()
        dayFormatter.dateFormat = "yyyy-MM-dd"
        for (id, name, unit, cumulative) in quantities {
            guard let type = HKQuantityType.quantityType(forIdentifier: id) else { continue }
            let stats: [HKStatistics] = await withCheckedContinuation { cont in
                let q = HKStatisticsCollectionQuery(quantityType: type, quantitySamplePredicate: HKQuery.predicateForSamples(withStart: start, end: end),
                                                    options: cumulative ? .cumulativeSum : .discreteAverage, anchorDate: start, intervalComponents: DateComponents(day: 1))
                q.initialResultsHandler = { _, results, _ in
                    var out: [HKStatistics] = []
                    results?.enumerateStatistics(from: start, to: end) { s, _ in out.append(s) }
                    cont.resume(returning: out)
                }
                store.execute(q)
            }
            for s in stats {
                let qty = cumulative ? s.sumQuantity() : s.averageQuantity()
                guard let v = qty?.doubleValue(for: unit), v > 0 else { continue }
                let day = dayFormatter.string(from: s.startDate)
                items.append(Item(source: .health, kind: .health, timestamp: s.startDate.addingTimeInterval(43_200).timeIntervalSince1970, title: name, isSelf: true,
                                  category: name, value: (v * 100).rounded() / 100, identity: ["health-daily", name, day]))
            }
        }
        let workouts: [HKWorkout] = await withCheckedContinuation { cont in
            let q = HKSampleQuery(sampleType: HKObjectType.workoutType(), predicate: HKQuery.predicateForSamples(withStart: start, end: end), limit: 2_000,
                                  sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: false)]) { _, samples, _ in
                cont.resume(returning: (samples as? [HKWorkout]) ?? [])
            }
            store.execute(q)
        }
        for w in workouts {
            let name = String(describing: w.workoutActivityType).replacingOccurrences(of: "HKWorkoutActivityType", with: "")
            items.append(Item(source: .health, kind: .workout, timestamp: w.startDate.timeIntervalSince1970, title: workoutName(w.workoutActivityType), isSelf: true,
                              category: "workout", value: w.duration / 60, identity: ["health-workout", w.uuid.uuidString, name]))
        }
        if let sleepType = HKObjectType.categoryType(forIdentifier: .sleepAnalysis) {
            let samples: [HKCategorySample] = await withCheckedContinuation { cont in
                let q = HKSampleQuery(sampleType: sleepType, predicate: HKQuery.predicateForSamples(withStart: start, end: end), limit: HKObjectQueryNoLimit, sortDescriptors: nil) { _, s, _ in
                    cont.resume(returning: (s as? [HKCategorySample]) ?? [])
                }
                store.execute(q)
            }
            var perDay: [String: Double] = [:]
            for s in samples where s.value != HKCategoryValueSleepAnalysis.inBed.rawValue && s.value != HKCategoryValueSleepAnalysis.awake.rawValue {
                perDay[dayFormatter.string(from: s.endDate), default: 0] += s.endDate.timeIntervalSince(s.startDate) / 3600
            }
            for (day, hours) in perDay {
                let ts = dayFormatter.date(from: day)?.addingTimeInterval(43_200).timeIntervalSince1970
                items.append(Item(source: .health, kind: .health, timestamp: ts, title: "Sleep (hours)", isSelf: true, category: "Sleep (hours)",
                                  value: (hours * 100).rounded() / 100, identity: ["health-daily", "Sleep (hours)", day]))
            }
        }
        return items
    }

    static func workoutName(_ t: HKWorkoutActivityType) -> String {
        switch t {
        case .running: return "Running"
        case .walking: return "Walking"
        case .cycling: return "Cycling"
        case .swimming: return "Swimming"
        case .traditionalStrengthTraining, .functionalStrengthTraining: return "Strength training"
        case .yoga: return "Yoga"
        case .basketball: return "Basketball"
        case .soccer: return "Football"
        case .hiking: return "Hiking"
        case .highIntensityIntervalTraining: return "HIIT"
        case .dance, .cardioDance, .socialDance: return "Dance"
        case .badminton: return "Badminton"
        case .tennis: return "Tennis"
        default: return "Workout"
        }
    }

    static func musicLibrary() async throws -> [Item] {
        let status = await withCheckedContinuation { cont in MPMediaLibrary.requestAuthorization { cont.resume(returning: $0) } }
        guard status == .authorized else { throw ConnectorError.denied("your Music library") }
        let songs = MPMediaQuery.songs().items ?? []
        return songs.prefix(20_000).compactMap { s in
            guard let title = s.title else { return nil }
            return Item(source: .music, kind: .save, timestamp: (s.lastPlayedDate ?? s.dateAdded).timeIntervalSince1970, title: title, isSelf: true,
                        counterpart: s.artist, category: s.genre ?? "library", value: Double(s.playCount),
                        identity: ["mp-song", String(s.persistentID)])
        }
    }

    static func pedometer() async throws -> [Item] {
        guard CMPedometer.isStepCountingAvailable() else { throw ConnectorError.unavailable("Step counting") }
        let pedometer = CMPedometer()
        let cal = Calendar.current
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        var items: [Item] = []
        for back in 0..<7 {
            let dayStart = cal.date(byAdding: .day, value: -back, to: cal.startOfDay(for: Date()))!
            let dayEnd = min(Date(), cal.date(byAdding: .day, value: 1, to: dayStart)!)
            let steps: Double? = await withCheckedContinuation { cont in
                pedometer.queryPedometerData(from: dayStart, to: dayEnd) { data, _ in cont.resume(returning: data?.numberOfSteps.doubleValue) }
            }
            if let steps, steps > 0 {
                items.append(Item(source: .motion, kind: .health, timestamp: dayStart.addingTimeInterval(43_200).timeIntervalSince1970, title: "Steps", isSelf: true,
                                  category: "Steps", value: steps, identity: ["health-daily", "Steps", f.string(from: dayStart)]))
            }
        }
        if items.isEmpty { throw ConnectorError.denied("Motion & Fitness") }
        return items
    }
}

/// One-shot current location (while the app is open) added to the timeline with a place name.
@MainActor
final class LocationSnapshot: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var continuation: CheckedContinuation<CLLocation?, Never>?

    func current() async -> Item? {
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        if manager.authorizationStatus == .notDetermined { manager.requestWhenInUseAuthorization() }
        let location: CLLocation? = await withCheckedContinuation { cont in
            continuation = cont
            manager.requestLocation()
        }
        guard let location else { return nil }
        let placemark = try? await CLGeocoder().reverseGeocodeLocation(location).first
        let name = [placemark?.name, placemark?.locality].compactMap { $0 }.joined(separator: ", ")
        return Item(source: .location, kind: .location, timestamp: Date().timeIntervalSince1970, title: name.isEmpty ? "Current place" : name,
                    isSelf: true, category: "check-in", lat: location.coordinate.latitude, lon: location.coordinate.longitude)
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        Task { @MainActor in self.continuation?.resume(returning: locations.last); self.continuation = nil }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in self.continuation?.resume(returning: nil); self.continuation = nil }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            let s = manager.authorizationStatus
            if s == .denied || s == .restricted { self.continuation?.resume(returning: nil); self.continuation = nil }
        }
    }
}
