package app.vikey.ime

/**
 * When the strip's nudges show (NudgeView in KeyboardView), kept in the keyboard's own preferences. Port of
 * iOS/Keyboard/Nudges.swift, same rules:
 *
 * - The review invite: once Vikey has switched languages on its own 100 times, and the user undid none of the
 *   last 20 switches; once a day at most while it's ignored. ✕ asks again at 500; then never. A tap: never again.
 * - The bug report: right after the user's 2nd undo in a day (a Backspace that puts back an auto-correct or an
 *   auto switch, or a manual switch just after an auto one): Vikey was just wrong. At most once a day and 3
 *   times a week; ✕ pauses it for 2 weeks; a tap: a month.
 *
 * Both show only on an empty strip, at a quiet moment (VikeyIME: the keyboard opening, a sentence's end, an undo),
 * never while a word is being typed; one at a time, the bug report first.
 */
class Nudges(private val d: Store, private val clock: () -> Double = { System.currentTimeMillis() / 1000.0 }) {
    enum class Kind(val raw: String) { REVIEW("review"), BUG("bug");
        companion object { fun of(raw: String) = entries.firstOrNull { it.raw == raw } } }

    /** Where the counters live (the keyboard's SharedPreferences; a map in tests). */
    interface Store { fun get(key: String): String?; fun set(key: String, value: String?) }

    companion object {
        const val REVIEW_AT = 100; const val REVIEW_AGAIN_AT = 500; const val CLEAN_SWITCHES = 20
        private const val SWITCHES = "nudge.switches"; private const val LAST_UNDO_AT = "nudge.lastUndoAtSwitch"
        private const val LAST_AUTO_SWITCH = "nudge.lastAutoSwitchTime"; private const val REVIEW_DONE = "nudge.reviewDone"
        private const val REVIEW_CLOSED = "nudge.reviewClosed"; private const val REVIEW_SHOWN = "nudge.reviewShownTime"
        private const val UNDOS = "nudge.undoTimes"; private const val BUG_SHOWN = "nudge.bugShownTimes"
        private const val BUG_PAUSED_UNTIL = "nudge.bugPausedUntil"
        private const val DAY = 86400.0
    }

    private val now get() = clock()
    private fun int(k: String) = d.get(k)?.toIntOrNull() ?: 0
    private fun double(k: String) = d.get(k)?.toDoubleOrNull() ?: 0.0
    private fun times(k: String) = d.get(k)?.split(',')?.mapNotNull { it.toDoubleOrNull() } ?: emptyList()
    private fun setTimes(k: String, t: List<Double>) = d.set(k, t.joinToString(","))

    val switches get() = int(SWITCHES)

    /** Vikey switched the language on its own. */
    fun autoSwitched() { d.set(SWITCHES, (switches + 1).toString()); d.set(LAST_AUTO_SWITCH, now.toString()) }

    /** The user undid what Vikey did (an auto-correct, an auto switch). */
    fun undone() {
        d.set(LAST_UNDO_AT, switches.toString())
        val day = now - DAY
        setTimes(UNDOS, (times(UNDOS) + now).filter { it > day })
    }

    /** A manual switch: an undo when it comes right after an auto switch (within 5 seconds). True when it was one. */
    fun manualSwitch(): Boolean { if (now - double(LAST_AUTO_SWITCH) >= 5) return false; undone(); return true }

    /** The nudge due now, if any: the bug report (only right after an undo), else the review invite. */
    fun due(afterUndo: Boolean = false): Kind? {
        if (afterUndo && bugDue()) return Kind.BUG
        return if (reviewDue()) Kind.REVIEW else null
    }

    private fun reviewDue(): Boolean {
        if (d.get(REVIEW_DONE) == "1" || now - double(REVIEW_SHOWN) < DAY) return false   // once a day at most
        val closed = int(REVIEW_CLOSED)
        if (closed >= 2 || switches < (if (closed == 0) REVIEW_AT else REVIEW_AGAIN_AT)) return false
        return d.get(LAST_UNDO_AT) == null || switches - int(LAST_UNDO_AT) >= CLEAN_SWITCHES
    }

    private fun bugDue(): Boolean {
        if (now < double(BUG_PAUSED_UNTIL) || times(UNDOS).count { it > now - DAY } < 2) return false   // two undos in the last day
        val shown = times(BUG_SHOWN)
        return shown.none { it > now - DAY } && shown.count { it > now - 7 * DAY } < 3
    }

    fun shown(k: Kind) {
        if (k == Kind.REVIEW) d.set(REVIEW_SHOWN, now.toString())
        if (k == Kind.BUG) setTimes(BUG_SHOWN, (times(BUG_SHOWN) + now).filter { it > now - 7 * DAY })
    }
    fun closed(k: Kind) = when (k) {
        Kind.REVIEW -> d.set(REVIEW_CLOSED, (int(REVIEW_CLOSED) + 1).toString())
        Kind.BUG -> d.set(BUG_PAUSED_UNTIL, (now + 14 * DAY).toString())
    }
    fun acted(k: Kind) = when (k) {
        Kind.REVIEW -> d.set(REVIEW_DONE, "1")
        Kind.BUG -> d.set(BUG_PAUSED_UNTIL, (now + 30 * DAY).toString())
    }
}

/** The keyboard's own preferences as a nudge store. */
class NudgePrefs(private val p: android.content.SharedPreferences) : Nudges.Store {
    override fun get(key: String): String? = p.getString(key, null)
    override fun set(key: String, value: String?) { p.edit().putString(key, value).apply() }
}
