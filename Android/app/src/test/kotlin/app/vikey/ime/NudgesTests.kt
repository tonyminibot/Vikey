package app.vikey.ime

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** When the nudges show (Nudges.kt), on a clock the test moves. Same cases as iOS/Tests/KeyboardLayoutTests.swift NudgesTests. */
class NudgesTests {
    private var t = 1_800_000_000.0
    private fun make() = Nudges(object : Nudges.Store {
        val m = HashMap<String, String>()
        override fun get(key: String) = m[key]
        override fun set(key: String, value: String?) { if (value == null) m.remove(key) else m[key] = value }
    }) { t }

    @Test fun reviewAfter100CleanSwitches() {
        val n = make()
        repeat(99) { n.autoSwitched() }
        assertNull(n.due())
        n.autoSwitched()
        assertEquals(Nudges.Kind.REVIEW, n.due())
        n.shown(Nudges.Kind.REVIEW)
        assertNull("once a day at most", n.due())
        t += 86401
        assertEquals(Nudges.Kind.REVIEW, n.due())
        n.closed(Nudges.Kind.REVIEW)
        t += 86401
        assertNull("✕: again at 500", n.due())
        repeat(400) { n.autoSwitched() }
        assertEquals(Nudges.Kind.REVIEW, n.due())
        n.acted(Nudges.Kind.REVIEW)
        t += 86401
        assertNull("rated: never again", n.due())
    }

    @Test fun noReviewRightAfterAnUndo() {
        val n = make()
        repeat(95) { n.autoSwitched() }
        n.undone()
        repeat(10) { n.autoSwitched() }
        assertNull("an undo in the last 20 switches", n.due())
        repeat(10) { n.autoSwitched() }
        assertEquals(Nudges.Kind.REVIEW, n.due())
    }

    @Test fun bugAfterTheSecondUndoInADay() {
        val n = make()
        n.undone()
        assertNull(n.due(afterUndo = true))
        n.undone()
        assertEquals(Nudges.Kind.BUG, n.due(afterUndo = true))
        assertNull("only right after an undo", n.due())
        n.shown(Nudges.Kind.BUG)
        n.undone()
        assertNull("once a day", n.due(afterUndo = true))
        t += 86401; n.undone(); n.undone()
        assertEquals(Nudges.Kind.BUG, n.due(afterUndo = true))
        n.closed(Nudges.Kind.BUG)
        t += 86401; n.undone(); n.undone()
        assertNull("✕: 2 weeks", n.due(afterUndo = true))
        t += 14 * 86400; n.undone(); n.undone()
        assertEquals(Nudges.Kind.BUG, n.due(afterUndo = true))
    }

    @Test fun manualSwitchRightAfterAnAutoOneIsAnUndo() {
        val n = make()
        n.autoSwitched(); t += 2; n.manualSwitch()
        n.autoSwitched(); t += 2; n.manualSwitch()
        assertEquals(Nudges.Kind.BUG, n.due(afterUndo = true))
        val m = make()
        m.autoSwitched(); t += 10; m.manualSwitch(); m.manualSwitch()
        assertNull("a switch long after isn't an undo", m.due(afterUndo = true))
    }

    /** Only undos of the last day count: two from yesterday and a manual switch today aren't a bug invite. */
    @Test fun oldUndosDontCount() {
        val n = make()
        n.undone(); n.undone()
        t += 86401
        n.manualSwitch()   // long after any auto switch: not an undo
        assertNull(n.due(afterUndo = true))
    }
}
