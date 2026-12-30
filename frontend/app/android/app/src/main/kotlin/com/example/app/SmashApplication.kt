package com.example.app

import android.app.Application
import android.app.NotificationChannel
import android.app.NotificationManager
import android.os.Build

/**
 * 앱 프로세스가 시작될 때 알림 채널을 만든다.
 *
 * 화면(MainActivity)이 아니라 여기서 만드는 이유: 앱이 꺼져 있을 때 온 알림은 화면 없이 프로세스만 시작하는데,
 * 그때 채널이 없으면 Firebase가 "Misc" 채널로 보낸다. 이미 있는 채널을 다시 만들어도 사용자가 바꾼 설정은 그대로다.
 */
class SmashApplication : Application() {
    override fun onCreate() {
        super.onCreate()
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return // 채널은 Android 8부터 있다
        getSystemService(NotificationManager::class.java)?.createNotificationChannel(
            NotificationChannel(
                getString(R.string.notification_channel_id),
                getString(R.string.notification_channel_name),
                NotificationManager.IMPORTANCE_HIGH, // 화면 위에 잠깐 뜬다
            ),
        )
    }
}
