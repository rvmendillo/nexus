package com.rey.nexus

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.viewModels
import androidx.core.splashscreen.SplashScreen.Companion.installSplashScreen
import com.rey.nexus.ui.NexusApp
import com.rey.nexus.ui.NexusViewModel

class MainActivity : ComponentActivity() {
    private val vm: NexusViewModel by viewModels()
    override fun onCreate(savedInstanceState: Bundle?) {
        val splash = installSplashScreen()
        super.onCreate(savedInstanceState)
        splash.setKeepOnScreenCondition { !vm.ready.value }
        enableEdgeToEdge()
        intent?.let { i ->
            if (i.action == android.content.Intent.ACTION_SEND) {
                @Suppress("DEPRECATION")
                (i.getParcelableExtra<android.net.Uri>(android.content.Intent.EXTRA_STREAM))?.let { vm.import(listOf(it)) }
            }
        }
        setContent { NexusApp(vm) }
    }
}
