import XCTest
@testable import NexusKit

final class ChatFormatTests: XCTestCase {
    func testDetectsFamiliesFromTemplates() {
        XCTAssertEqual(ChatFormat.detect(template: "{{ '<|turn>model\\n' }}", architecture: "gemma4"), .gemma4)
        XCTAssertEqual(ChatFormat.detect(template: "<|im_start|>assistant\n<think>\n\n</think>", architecture: "qwen35"), .chatmlNoThink)
        XCTAssertEqual(ChatFormat.detect(template: "<|im_start|>assistant\n", architecture: "lfm2"), .chatml)
        XCTAssertEqual(ChatFormat.detect(template: "<start_of_turn>model", architecture: "gemma3"), .gemma)
        XCTAssertEqual(ChatFormat.detect(template: "<|start_header_id|>", architecture: "llama"), .llama3)
        XCTAssertEqual(ChatFormat.detect(template: "<|assistant|><|end|>", architecture: "phi3"), .phi)
        XCTAssertEqual(ChatFormat.detect(template: "[INST]", architecture: "mistral3"), .mistral)
        XCTAssertEqual(ChatFormat.detect(template: "<|start_of_role|>", architecture: "granite"), .granite)
        XCTAssertEqual(ChatFormat.detect(template: nil, architecture: "qwen35"), .chatmlNoThink)
        XCTAssertEqual(ChatFormat.detect(template: nil, architecture: "unknown"), .chatml)
    }

    func testChatMLNoThinkPrompt() {
        let s = ChatFormat.chatmlNoThink.render([.system("S"), .user("Hi")])
        XCTAssertEqual(s, "<|im_start|>system\nS<|im_end|>\n<|im_start|>user\nHi<|im_end|>\n<|im_start|>assistant\n<think>\n\n</think>\n\n")
    }

    func testRenderedHistoryExtendsPreviousPromptPlusReply() {
        for format in ChatFormat.allCases {
            let first = format.render([.system("S"), .user("Hi")])
            let reply = "Hello there!"
            let second = format.render([.system("S"), .user("Hi"), .assistant(reply), .user("Next")])
            XCTAssertTrue(second.hasPrefix(first + reply), "\(format) history must extend the cached prompt")
        }
    }

    func testGemmaMergesSystemIntoFirstUserTurn() {
        let s = ChatFormat.gemma.render([.system("Be kind."), .user("Hi"), .assistant("Hello!"), .user("Bye")])
        XCTAssertEqual(s, "<start_of_turn>user\nBe kind.\n\nHi<end_of_turn>\n<start_of_turn>model\nHello!<end_of_turn>\n<start_of_turn>user\nBye<end_of_turn>\n<start_of_turn>model\n")
    }

    func testGemma4Format() {
        let s = ChatFormat.gemma4.render([.system("S"), .user("U")])
        XCTAssertEqual(s, "<|turn>system\nS<turn|>\n<|turn>user\nU<turn|>\n<|turn>model\n")
    }

    func testNormalizationMergesConsecutiveUserTurns() {
        let turns = ChatFormat.normalized([.system("s"), .user("a"), .user("b"), .assistant("c")])
        XCTAssertEqual(turns.count, 3)
        XCTAssertEqual(turns[1].content, "a\n\nb")
    }

    func testFilterStripsThinkingAndStopsAtStopString() {
        var f = StreamingOutputFilter(stops: ChatFormat.chatml.stopStrings)
        var out = ""
        for piece in ["<th", "ink>secret", " plan</thi", "nk>Hello", " there<|im", "_end|>ignored"] { out += f.feed(piece) }
        out += f.finish()
        XCTAssertEqual(out, "Hello there")
        XCTAssertTrue(f.stopped)
    }

    func testFilterPassesPlainTextAndHoldsPartialMarkers() {
        var f = StreamingOutputFilter(stops: ["<turn|>"])
        XCTAssertEqual(f.feed("Hi <"), "Hi ")
        XCTAssertEqual(f.feed("3 you"), "<3 you")
        XCTAssertEqual(f.finish(), "")
    }

    func testGemma4ChannelThinkingIsRemoved() {
        var f = StreamingOutputFilter(stops: ChatFormat.gemma4.stopStrings)
        let out = f.feed("<|channel>thought\nhmm<channel|>Answer<turn|>") + f.finish()
        XCTAssertEqual(out, "Answer")
    }

    func testUTF8AccumulatorWaitsForCompleteCharacters() {
        var acc = UTF8Accumulator()
        let bytes = Array("Hi 😀 ñ".utf8)
        var out = ""
        for b in bytes { out += acc.append([b]) }
        out += acc.flush()
        XCTAssertEqual(out, "Hi 😀 ñ")
        var acc2 = UTF8Accumulator()
        let emoji = Array("😀".utf8)
        XCTAssertEqual(acc2.append(Array(emoji.prefix(2))), "")
        XCTAssertEqual(acc2.append(Array(emoji.suffix(2))), "😀")
    }
}
