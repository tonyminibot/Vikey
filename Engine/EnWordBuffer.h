//
//  EnWordBuffer.h
//  Vikey
//
//  Tracks words and single-character delimiters typed while in English mode (since the last click,
//  manual switch, shortcut, cursor jump or line break) so Backspace across spaces, digits, punctuation
//  or mistyped words accurately restores word-start validity and look-back context instead of getting
//  stuck in a non-converting state.
//

#ifndef EnWordBuffer_h
#define EnWordBuffer_h

#include "Engine.h"
#include <cstring>

#define EN_HIST_CAP 64

struct EnHistItem {
    bool isWord;
    bool valid;         // word: eligible for look-back; delim: a word starting right after this delim is valid
    bool isSpace;       // delim: plain KEY_SPACE
    bool restored;      // word: auto-switch put this word back from VN to EN
    bool pausedMidWord; // word: was already being typed when the 5s manual-switch pause expired
    bool undone;        // word: user undid EN->VN conversion and finished this word unchanged (D32)
    Uint8 count;        // word: number of keys stored in keys[]
    int extraChars;     // word: screen characters beyond count (long word overflow, or doubled-key word length)
    Uint32 keys[MAX_BUFF];
};

struct EnWordBuffer {
    Uint32 keys[MAX_BUFF];
    int count = 0;
    int extraLetters = 0;
    int doublePrefixChars = 0; // screen chars of the prefix when a doubled tone key switched mid-word from VN to EN
    bool baseValid = true;     // validity at the bottom of hist[] (when histLen == 0)
    bool afterDouble = false;
    bool restoredUnchanged = false;
    bool pausedMidWord = false;
    bool reopenedUndone = false;
    bool reopenedFromHistory = false;
    bool afterShortcut = false;

    Uint32 undoneKeys[MAX_BUFF];
    int undoneCount = 0;

    EnHistItem hist[EN_HIST_CAP];
    int histLen = 0;

    // Look-back context derived from hist[] (most recent space-separated valid words before the open word).
    Uint32 prevKeys[2][MAX_BUFF];
    int prevCounts[2] = {0, 0};
    int prevN = 0;
    bool prevRestored = false;

    // D51: ← → round trip snapshot.
    struct NavSnapshot {
        Uint32 keys[MAX_BUFF];
        int count;
        int extraLetters;
        int doublePrefixChars;
        bool baseValid;
        bool afterDouble;
        bool restoredUnchanged;
        bool pausedMidWord;
        bool reopenedUndone;
        bool reopenedFromHistory;
        int histLen;
        EnHistItem hist[EN_HIST_CAP];
    };
    int navOffset = 0;
    NavSnapshot nav = {};

    static bool isLetterKey(Uint16 key) {
        switch (key) {
            case KEY_A: case KEY_B: case KEY_C: case KEY_D: case KEY_E: case KEY_F: case KEY_G: case KEY_H: case KEY_I:
            case KEY_J: case KEY_K: case KEY_L: case KEY_M: case KEY_N: case KEY_O: case KEY_P: case KEY_Q: case KEY_R:
            case KEY_S: case KEY_T: case KEY_U: case KEY_V: case KEY_W: case KEY_X: case KEY_Y: case KEY_Z:
                return true;
        }
        return false;
    }

    static bool isDigitKey(Uint16 key) {
        return IS_NUMBER_KEY(key);
    }

    static bool isWhitespaceKey(Uint16 key) {
        return key == KEY_SPACE || key == KEY_RETURN || key == KEY_ENTER || key == KEY_TAB;
    }

    static bool isWordStartKey(Uint16 key, bool shift) {
        return isWhitespaceKey(key) || (key == KEY_9 && shift) || key == KEY_LEFT_BRACKET || key == KEY_QUOTE;
    }

    static bool isHardBreakKey(Uint16 key, bool shift) {
        if (key == KEY_SPACE) return false;   // Shift+Space is still a space, not a hard break
        if (key == KEY_RETURN || key == KEY_ENTER || key == KEY_TAB || key == KEY_ESC) return true;
        return keyCodeToCharacter(key | (shift ? CAPS_MASK : 0)) == 0;
    }

    bool hasOpenWord() const {
        return count > 0 || extraLetters > 0 || doublePrefixChars > 0;
    }

    bool currentStartValid() const {
        return histLen > 0 ? hist[histLen - 1].valid : baseValid;
    }

    bool isValidWord() const {
        return currentStartValid() && extraLetters == 0 && doublePrefixChars == 0 &&
               !pausedMidWord && !reopenedFromHistory;
    }

    bool isUndoneWord() const {
        if (reopenedUndone) return true;
        return undoneCount > 0 && count == undoneCount && extraLetters == 0 &&
               doublePrefixChars == 0 && !memcmp(keys, undoneKeys, count * sizeof(Uint32));
    }

    void clearOpenWord() {
        count = 0;
        extraLetters = 0;
        doublePrefixChars = 0;
        afterDouble = false;
        restoredUnchanged = false;
        pausedMidWord = false;
        reopenedUndone = false;
        reopenedFromHistory = false;
        afterShortcut = false;
    }

    void reset(bool valid) {
        clearOpenWord();
        baseValid = valid;
        undoneCount = 0;
        histLen = 0;
        navOffset = 0;
        prevN = 0;
        prevRestored = false;
    }

    void onPauseExpired() {
        if (hasOpenWord()) pausedMidWord = true;
        if (navOffset < 0 && (nav.count > 0 || nav.extraLetters > 0 || nav.doublePrefixChars > 0)) {
            nav.pausedMidWord = true;
        }
    }

    void syncPrev() {
        prevN = 0;
        prevRestored = false;
        if (histLen < 2) return;
        const EnHistItem& d0 = hist[histLen - 1];
        const EnHistItem& w0 = hist[histLen - 2];
        if (d0.isWord || !d0.isSpace || !w0.isWord || !w0.valid || w0.count < 1 || w0.extraChars > 0) return;
        memcpy(prevKeys[0], w0.keys, w0.count * sizeof(Uint32));
        prevCounts[0] = w0.count;
        prevRestored = w0.restored;
        prevN = 1;
        if (histLen < 4) return;
        const EnHistItem& d1 = hist[histLen - 3];
        const EnHistItem& w1 = hist[histLen - 4];
        if (d1.isWord || !d1.isSpace || !w1.isWord || !w1.valid || w1.count < 1 || w1.extraChars > 0) return;
        memcpy(prevKeys[1], w1.keys, w1.count * sizeof(Uint32));
        prevCounts[1] = w1.count;
        prevN = 2;
    }

    void pushItem(const EnHistItem& item) {
        if (histLen >= EN_HIST_CAP) {
            // Drop up to and including the oldest delimiter so hist[] always alternates cleanly and baseValid
            // reflects the dropped delimiter that remains on screen before the new hist[0].
            int drop = 1;
            if (hist[0].isWord && histLen >= 2 && !hist[1].isWord) drop = 2;
            baseValid = hist[drop - 1].valid;
            memmove(hist, hist + drop, (histLen - drop) * sizeof(EnHistItem));
            histLen -= drop;
        }
        hist[histLen++] = item;
    }

    void pushWord(const Uint32* wKeys, int wCount, int wExtra, bool wValid, bool wRestored,
                  bool wPausedMidWord = false, bool wUndone = false) {
        EnHistItem item = {};
        item.isWord = true;
        item.valid = wValid && wCount >= 1 && wExtra == 0;
        item.isSpace = false;
        item.restored = wRestored;
        item.pausedMidWord = wPausedMidWord;
        item.undone = wUndone;
        item.count = (Uint8)(wCount > 0 ? wCount : 0);
        item.extraChars = wExtra > 0 ? wExtra : 0;
        if (item.count > 0) memcpy(item.keys, wKeys, item.count * sizeof(Uint32));
        pushItem(item);
    }

    void pushDelim(bool isSpace, bool nextValid) {
        EnHistItem item = {};
        item.isWord = false;
        item.valid = nextValid;
        item.isSpace = isSpace;
        item.restored = false;
        item.count = 0;
        item.extraChars = 0;
        pushItem(item);
    }

    /// Called right after VN -> EN auto-switch.
    void onAutoSwitchFromVi(int correctedCount, bool atWordBreak, Uint16 breakKey, bool breakShift,
                            bool wordWasAtValidStart, bool trackRestoredPrev = true) {
        if (!atWordBreak) {
            // Doubled tone key mid-word: correctedCount + 1 letters of this word are on screen.
            reset(wordWasAtValidStart);
            doublePrefixChars = correctedCount + 1;
            afterDouble = true;
            return;
        }
        if (isHardBreakKey(breakKey, breakShift)) {
            reset(isWhitespaceKey(breakKey));
            return;
        }
        reset(true);
        if (trackRestoredPrev && vAutoSwitchRestoredCount > 0 && vAutoSwitchRestoredCount <= MAX_BUFF - 2) {
            pushWord(vAutoSwitchRestoredKeys, vAutoSwitchRestoredCount, 0, true, true);
        } else if (correctedCount > 0) {
            pushWord(nullptr, 0, correctedCount, false, true);
        }
        pushDelim(breakKey == KEY_SPACE, isWhitespaceKey(breakKey));
        syncPrev();
    }

    /// Called right after Backspace undid an EN -> VN fix and returned to English mode (D32).
    void onUndoToEnglish(const Uint32* uKeys, int uCount) {
        navOffset = 0;
        clearOpenWord();
        undoneCount = 0;
        if (uCount > 0 && uCount <= MAX_BUFF - 2) {
            // hist[] still holds whatever preceded the word before it converted to Vietnamese.
            memcpy(keys, uKeys, uCount * sizeof(Uint32));
            count = uCount;
            memcpy(undoneKeys, uKeys, uCount * sizeof(Uint32));
            undoneCount = uCount;
            syncPrev();
        } else {
            reset(false);
        }
    }

    /// Plain ← / → navigation (D51). Returns true when handled.
    bool onPlainArrow(Uint16 key) {
        if (key == KEY_LEFT && navOffset == 0 && (hasOpenWord() || prevN > 0 || histLen > 0)) {
            memcpy(nav.keys, keys, count * sizeof(Uint32));
            nav.count = count;
            nav.extraLetters = extraLetters;
            nav.doublePrefixChars = doublePrefixChars;
            nav.baseValid = baseValid;
            nav.afterDouble = afterDouble;
            nav.restoredUnchanged = restoredUnchanged;
            nav.pausedMidWord = pausedMidWord;
            nav.reopenedUndone = reopenedUndone;
            nav.reopenedFromHistory = reopenedFromHistory;
            nav.histLen = histLen;
            if (histLen > 0) memcpy(nav.hist, hist, histLen * sizeof(EnHistItem));
            clearOpenWord();
            baseValid = false;
            histLen = 0;
            prevN = 0;
            prevRestored = false;
            navOffset = -1;
            return true;
        }
        if (navOffset < 0) {
            if (key == KEY_LEFT) {
                navOffset--;
            } else if (++navOffset == 0) {
                memcpy(keys, nav.keys, nav.count * sizeof(Uint32));
                count = nav.count;
                extraLetters = nav.extraLetters;
                doublePrefixChars = nav.doublePrefixChars;
                baseValid = nav.baseValid;
                afterDouble = nav.afterDouble;
                restoredUnchanged = nav.restoredUnchanged;
                pausedMidWord = nav.pausedMidWord;
                reopenedUndone = nav.reopenedUndone;
                reopenedFromHistory = nav.reopenedFromHistory;
                histLen = nav.histLen;
                if (histLen > 0) memcpy(hist, nav.hist, histLen * sizeof(EnHistItem));
                syncPrev();
            }
            return true;
        }
        reset(false);
        return true;
    }

    void onLetter(Uint16 key, bool caps) {
        navOffset = 0;
        afterShortcut = false;
        restoredUnchanged = false;
        reopenedUndone = false;
        if (count < MAX_BUFF - 2 && extraLetters == 0) {
            keys[count++] = key | (caps ? CAPS_MASK : 0);
        } else {
            extraLetters++;
        }
    }

    void onBackspace() {
        navOffset = 0;
        if (extraLetters > 0) {
            extraLetters--;
            restoredUnchanged = false;
            reopenedUndone = false;
            if (!hasOpenWord()) { pausedMidWord = false; reopenedFromHistory = false; }
            return;
        }
        if (count > 0) {
            count--;
            restoredUnchanged = false;
            reopenedUndone = false;
            if (!hasOpenWord()) { pausedMidWord = false; reopenedFromHistory = false; }
            return;
        }
        if (doublePrefixChars > 0) {
            afterDouble = false;
            doublePrefixChars--;
            if (!hasOpenWord()) { pausedMidWord = false; reopenedFromHistory = false; }
            return;
        }
        if (histLen > 0) {
            histLen--; // pop the delimiter right before the caret
            if (histLen > 0 && hist[histLen - 1].isWord) {
                EnHistItem w = hist[--histLen];
                if (w.count > 0) memcpy(keys, w.keys, w.count * sizeof(Uint32));
                count = w.count;
                extraLetters = w.extraChars;
                doublePrefixChars = 0;
                afterDouble = false;
                restoredUnchanged = w.restored;
                pausedMidWord = w.pausedMidWord;
                reopenedUndone = w.undone;
                // Do not auto-convert a word reached by Backspace across a delimiter (the app may have
                // autocorrected it after the space, and D69 forgets a word once Backspace enters it).
                // Deleting all of its characters clears this flag and restores the boundary before it.
                reopenedFromHistory = hasOpenWord();
            }
            syncPrev();
            return;
        }
        prevN = 0;
        prevRestored = false;
        afterDouble = false;
        restoredUnchanged = false;
        pausedMidWord = false;
        reopenedUndone = false;
        reopenedFromHistory = false;
        if (!afterShortcut) baseValid = false;
    }

    void onDigit() {
        navOffset = 0;
        bool nextValid = !hasOpenWord() && currentStartValid();
        if (hasOpenWord()) {
            if (doublePrefixChars > 0) pushWord(nullptr, 0, doublePrefixChars + count + extraLetters, false, false, pausedMidWord, false);
            else pushWord(keys, count, extraLetters, isValidWord(), restoredUnchanged, pausedMidWord, reopenedUndone);
        }
        clearOpenWord();
        pushDelim(false, nextValid);
        syncPrev();
    }

    /// Closes the open word after a non-converting delimiter (or after vAutoSwitchFixDoubledKey).
    void commitDelimiter(Uint16 key, bool shift, int fixedDoubleChars = -1, bool wasUndone = false) {
        navOffset = 0;
        if (isHardBreakKey(key, shift)) {
            reset(isWordStartKey(key, shift));
            return;
        }
        if (fixedDoubleChars >= 0) {
            clearOpenWord();
            if (fixedDoubleChars > 0) pushWord(nullptr, 0, fixedDoubleChars, false, true);
            pushDelim(key == KEY_SPACE, isWhitespaceKey(key));
            syncPrev();
            return;
        }
        if (hasOpenWord()) {
            if (doublePrefixChars > 0) {
                pushWord(nullptr, 0, doublePrefixChars + count + extraLetters, false, false, pausedMidWord, false);
            } else {
                pushWord(keys, count, extraLetters, isValidWord(), restoredUnchanged, pausedMidWord, wasUndone);
            }
        }
        clearOpenWord();
        pushDelim(key == KEY_SPACE, isWordStartKey(key, shift));
        syncPrev();
    }
};

#endif /* EnWordBuffer_h */
