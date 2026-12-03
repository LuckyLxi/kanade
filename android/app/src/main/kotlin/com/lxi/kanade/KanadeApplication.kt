package com.lxi.kanade

import android.app.Application
import com.ryanheise.audioservice.AudioServicePlugin

class KanadeApplication : Application() {
    override fun onCreate() {
        super.onCreate()
        SessionKey.install(this)
        MediaStoreBridge.install(this)
        // 播放所在的引擎由 audio_service 建，悬浮歌词接在它上面
        AudioServicePlugin.setEngineListener { FloatingLyrics.attach(this, it) }
    }
}
