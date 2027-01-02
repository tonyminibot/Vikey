//
//  Driver.cpp
//  Vikey
//

#include "Driver.h"
#include <cstring>

static Uint16 letterKeys[26] = {KEY_A,KEY_B,KEY_C,KEY_D,KEY_E,KEY_F,KEY_G,KEY_H,KEY_I,KEY_J,KEY_K,KEY_L,KEY_M,KEY_N,
                                KEY_O,KEY_P,KEY_Q,KEY_R,KEY_S,KEY_T,KEY_U,KEY_V,KEY_W,KEY_X,KEY_Y,KEY_Z};
static bool isLetterKey(Uint16 key) { for (Uint16 k : letterKeys) if (k == key) return true; return false; }
static char16_t charOf(Uint32 d) { return (d & CHAR_CODE_MASK) ? (char16_t)(d & 0xFFFF) : (char16_t)keyCodeToCharacter(d); }
static char16_t typedChar(Uint16 key, bool shift) {
    if (key == KEY_RETURN || key == KEY_ENTER) return u'\n';
    return keyCodeToCharacter(key | (shift ? CAPS_MASK : 0));
}

VikeyDriver::VikeyDriver() { H = (vKeyHookState*)vKeyInit(); }

void VikeyDriver::engineOutput(VKEdit& e, Uint16 key, bool shift) {
    e.deleteCount = H->backspaceCount;
    for (int i = H->newCharCount - 1; i >= 0; i--) e.text.push_back(charOf(H->charData[i]));
    if (H->code == vRestore || H->code == vRestoreAndStartNewSession) { char16_t ch = typedChar(key, shift); if (ch) e.text.push_back(ch); }
    if (H->code == vRestoreAndStartNewSession) startNewSession();
}

void VikeyDriver::rememberFix(int corrected, Uint16 key, bool shift) {
    undoActive = false;
    char16_t brk = typedChar(key, shift);
    if (!brk || brk == u'\n' || vAutoSwitchUndoCount <= 0 || corrected <= 0) return;
    //only a fix of the last word is undone; one that also fixed earlier words stays (D20)
    for (int x = 0; x < vAutoSwitchUndoCount; x++)
        if ((vAutoSwitchUndoData[x] & 0xFFFF) == KEY_SPACE && !(vAutoSwitchUndoData[x] & CHAR_CODE_MASK)) return;
    undoText.clear();
    for (int x = 0; x < vAutoSwitchUndoCount; x++) undoText.push_back(charOf(vAutoSwitchUndoData[x]));
    //like the Mac: Backspace takes the break key too, the cursor ends up at the end of the original word
    undoKeyCount = 0;
    for (int x = 0; x < vAutoSwitchUndoCount && x < MAX_BUFF; x++) {
        if (vAutoSwitchUndoData[x] & CHAR_CODE_MASK) { undoKeyCount = 0; break; }
        undoKeys[undoKeyCount++] = vAutoSwitchUndoData[x];
    }
    undoRemove = corrected + 1;
    undoLanguage = vLanguage;
    undoBreakGone = false;
    undoActive = true;
}

void VikeyDriver::switchTo(int lang) { vLanguage = lang; startNewSession(); vAutoSwitchForget(); autoSwitches++; }

void VikeyDriver::updatePause(double now) {
    if (paused && now >= pauseUntil) {
        paused = false;
        vAutoSwitchByTyping = autoSwitch ? 1 : 0;
        enBuf.onPauseExpired();   // skip any word already mid-typing; if after a space, the next word is checked
    }
    if (!paused) vAutoSwitchByTyping = autoSwitch ? 1 : 0;
}

void VikeyDriver::manualSwitch(double now) {
    undoActive = false;
    enBuf.reset(true);
    vAutoSwitchForget();
    vLanguage = vLanguage ? 0 : 1;
    startNewSession();
    if (pauseAfterManual > 0) { paused = true; pauseUntil = now + pauseAfterManual; vAutoSwitchByTyping = 0; }
}

void VikeyDriver::setLanguage(int language) {
    if (vLanguage == language) return;
    vLanguage = language;
    resetContext();
}

void VikeyDriver::resetContext() {
    undoActive = false;
    enBuf.reset(true);
    startNewSession();
    vAutoSwitchForget();
}

VKEdit VikeyDriver::press(Uint16 key, bool shift, double now) {
    VKEdit e;
    updatePause(now);
    //Backspace right after an auto-fix: the first one takes only the break key, the fixed word stays
    //("được " ⌫ "," -> "được,"); a second one right after puts the typed keys and the language back
    bool keepUndo = false;
    if (key == KEY_DELETE && undoActive && !undoBreakGone) { undoBreakGone = true; keepUndo = true; }
    else if (key == KEY_DELETE && undoActive) {
        undoActive = false;
        e.deleteCount = undoRemove - 1;   // the break key is gone already
        e.text = undoText;
        if (vLanguage != undoLanguage) { vLanguage = undoLanguage; e.languageChanged = true; }
        startNewSession();
        vAutoSwitchForget();
        if (vLanguage == 0 && undoKeyCount > 0) {
            //back in English with the typed keys on screen: they are the current word again ("vaay" + "j" -> "vậy")
            enBuf.onUndoToEnglish(undoKeys, undoKeyCount);
        } else {
            enBuf.reset(false);
        }
        undos++;
        return e;
    }
    undoActive = keepUndo;
    if (vLanguage == 1) {
        vAutoSwitchRequest = -1;
        vKeyHandleEvent(vKeyEvent::Keyboard, vKeyEventState::KeyDown, key, shift ? 1 : 0, false);
        if (H->code == vDoNothing) {
            if (key == KEY_DELETE) e.deleteCount = 1;
            else { char16_t ch = typedChar(key, shift); if (ch) e.text.push_back(ch); }
        } else {
            bool atBreak = vAutoSwitchRequest == 0 && !isLetterKey(key);
            bool wasWordStart = vAutoSwitchWasWordStart();
            int corrected = H->newCharCount;
            engineOutput(e, key, shift);
            if (vAutoSwitchRequest == 0) {
                vAutoSwitchRequest = -1;
                if (atBreak) rememberFix(corrected, key, shift);
                switchTo(0);
                e.languageChanged = true;
                enBuf.onAutoSwitchFromVi(corrected, atBreak, key, shift, wasWordStart);
            }
        }
        return e;
    }
    // English mode
    if ((key == KEY_LEFT || key == KEY_RIGHT) && !shift) {
        enBuf.onPlainArrow(key);
        return e;
    }
    enBuf.navOffset = 0;
    if (isLetterKey(key)) {
        enBuf.onLetter(key, shift);
        e.text.push_back(typedChar(key, shift));
        return e;
    }
    if (key == KEY_DELETE) {
        enBuf.onBackspace();
        e.deleteCount = 1;
        return e;
    }
    if (EnWordBuffer::isDigitKey(key) && !shift) {   // digits after a space start a word of their own ("5trawm" -> "5trăm", D33); glued to letters, a code
        enBuf.onDigit();
        e.text.push_back(typedChar(key, shift));
        return e;
    }
    bool wordEnd = key == KEY_SPACE || key == KEY_COMMA || key == KEY_DOT || key == KEY_SEMICOLON || key == KEY_RETURN || key == KEY_ENTER ||
                   (shift && (key == KEY_SLASH || key == KEY_1 || key == KEY_QUOTE || key == KEY_0));
    // Enter sends what's on screen (D62): it ends the word but never fixes it; a word to fix gets a space or . first
    bool fixAt = wordEnd && key != KEY_RETURN && key != KEY_ENTER;
    int count = enBuf.count;
    bool valid = enBuf.isValidWord();
    bool afterDouble = enBuf.afterDouble;
    bool restoredUnchanged = enBuf.restoredUnchanged;
    if (afterDouble && fixAt && vAutoSwitchFixDoubledKey(enBuf.keys, count)) {
        int corrected = H->newCharCount;
        enBuf.commitDelimiter(key, shift, corrected);
        engineOutput(e, key, shift);
        rememberFix(corrected, key, shift);
        return e;
    }
    const Uint32* prev[2] = {enBuf.prevKeys[0], enBuf.prevKeys[1]};
    vAutoSwitchPrevRestored = enBuf.prevRestored && enBuf.prevN >= 1;
    bool same = enBuf.undoneCount > 0 && count == enBuf.undoneCount && enBuf.extraLetters == 0 &&
                enBuf.doublePrefixChars == 0 && !memcmp(enBuf.keys, enBuf.undoneKeys, count * sizeof(Uint32));
    if (wordEnd) enBuf.undoneCount = 0;
    bool converted = fixAt && valid && count >= 2 && !same && !restoredUnchanged &&
                     vAutoSwitchCheckEnglishWord(enBuf.keys, count, prev, enBuf.prevCounts, enBuf.prevN);
    if (converted) {
        enBuf.reset(true);
        int corrected = H->newCharCount;
        engineOutput(e, key, shift);
        rememberFix(corrected, key, shift);
        switchTo(1);
        e.languageChanged = true;
        return e;
    }
    enBuf.commitDelimiter(key, shift);
    char16_t ch = typedChar(key, shift); if (ch) e.text.push_back(ch);
    return e;
}
