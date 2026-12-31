package com.vuhpquang.calslide.core

/** What marks today (Settings → Today, the Mac's three switches). With all of them off, today is only its date in the accent. */
data class TodayStyle(val border: Boolean = true, val background: Boolean = true, val badge: Boolean = true)
