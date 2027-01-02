// Backspace-undo then typing on (D32): the word put back is the current word again.
// Also: a switch or a click starts fresh, Backspace doesn't reopen a word typed before it.
// usage: undo_test   (exit 1 on a failure)   keys: '<' Backspace, '|' VI/EN switch, '!' click (Mac, Windows, Linux), '\n' Enter
#include "Driver.h"
#include <cstdio>
#include <string>
int vLanguage = 1, vSwitchKeyStatus = 0, vCheckSpelling = 1, vUseModernOrthography = 1, vRestoreIfWrongSpelling = 1,
    vFixRecommendBrowser = 1, vUseSmartSwitchKey = 1, vOtherLanguage = 1, vAutoSwitchByTyping = 1;
static Uint16 K(char c) { static const Uint16 L[26] = {KEY_A,KEY_B,KEY_C,KEY_D,KEY_E,KEY_F,KEY_G,KEY_H,KEY_I,KEY_J,KEY_K,KEY_L,KEY_M,KEY_N,KEY_O,KEY_P,KEY_Q,KEY_R,KEY_S,KEY_T,KEY_U,KEY_V,KEY_W,KEY_X,KEY_Y,KEY_Z};
    return c == ' ' ? KEY_SPACE : c == '\n' ? KEY_RETURN : c == '<' ? KEY_DELETE : c == ',' ? KEY_COMMA : c == '.' ? KEY_DOT : L[c - 'a']; }
static std::string type(const char* keys, bool scoreEachKey) {
    VikeyDriver d; vLanguage = 1; d.resetContext(); std::u16string t;
    std::string prefix;
    for (const char* p = keys; *p; p++) {
        if (*p == '|') { d.manualSwitch(0); continue; }
        if (*p == '!') { vKeyHandleEvent(vKeyEvent::Mouse, vKeyEventState::MouseDown, 0); continue; }   //what the desktop apps send on a click
        const bool shift = *p >= 'A' && *p <= 'Z';
        const char letter = shift ? char(*p + ('a' - 'A')) : *p;
        VKEdit e = d.press(K(letter), shift, 0); for (int i = 0; i < e.deleteCount && !t.empty(); i++) t.pop_back(); t += e.text;
        if (scoreEachKey && letter >= 'a' && letter <= 'z') {
            prefix += letter;
            vAutoSwitchWordScore(1, prefix.c_str(), nullptr, nullptr);
        } else prefix.clear();
    }
    std::string o; for (char16_t c : t) { unsigned u = c; if (u < 0x80) o += (char)u; else if (u < 0x800) { o += (char)(0xC0 | u >> 6); o += (char)(0x80 | (u & 63)); } else { o += (char)(0xE0 | u >> 12); o += (char)(0x80 | ((u >> 6) & 63)); o += (char)(0x80 | (u & 63)); } }
    return o;
}
int main() {
    struct { const char* keys; const char* want; const char* why; bool scoreEachKey = false; } cases[] = {
        {"Terrible ", "Terrible ", "keep the capital when restoring a doubled tone key"},
        {"Terrible ", "Terrible ", "suggestion scoring after each letter keeps the capital", true},
        {"currentState ", "currentState ", "restore the full identifier at the boundary"},
        {"currentState <", "currentState", "first Backspace: only the space goes, the fix stays"},
        {"currentState <<", "curentState", "second Backspace: Undo restores the pre-boundary spelling"},
        {"currentState <.", "currentState.", "Backspace to add punctuation keeps the fix"},
        {"dessert ", "dessert ", "keep the typed word even when desert is also English"},
        {"dessert <<", "desert", "Undo the doubled-key repair"},
        {"merge <,", "merge,", "Vietnamese mode, English word: Backspace to add a comma keeps the English (Tony 2026-11-12)"},
        {"merge <<", "mẻge", "second Backspace puts the Vietnamese back"},
        {"push\n", "púh\n", "Enter sends what's on screen: no fix at Enter (D62, Tony 2026-11-15)"},
        {"push \n", "push \n", "a space before Enter still fixes"},
        {"booj source vaay\n", "bộ source vaay\n", "English mode: no fix at Enter either"},
        {"booj source vaay \n", "bộ source vây \n", "space first, then Enter"},
        {"booj source vaay.\n", "bộ source vây.\n", "or a dot"},
        {"Sapa ", "Sapa ", "restore an unlisted multi-syllable literal"},
        {"Sapa <", "Sapa", "first Backspace: only the space goes"},
        {"Sapa <,", "Sapa,", "Backspace to add a comma keeps the English word"},
        {"Sapa <<", "Sâp", "Undo the unknown-word repair"},
        {"been Momo ", "bên Momo ", "unknown name does not rewrite previous Vietnamese"},
        {"been Momo <<", "bên Môm", "Undo changes only the unknown name"},
        {"booj source vaay ", "bộ source vây ", "English word that is Vietnamese: fixed"},
        {"booj source vaay <", "bộ source vây", "first Backspace: only the space goes, the word stays Vietnamese"},
        {"booj source vaay <,", "bộ source vây,", "Backspace to add a comma keeps the Vietnamese word (Tony 2026-11-10)"},
        {"booj source vaay <j ", "bộ source vậy ", "typing on after the space went: the Vietnamese word takes the tone"},
        {"booj source vaay <<", "bộ source vaay", "second Backspace puts the keys back"},
        {"booj source vaay <<j ", "bộ source vậy ", "typing on: the whole word is checked again (Tony 2026-10-29)"},
        {"booj source vaay << ", "bộ source vaay ", "the same word again stays as typed"},
        {"booj source vaay << < ", "bộ source vaay ", "reopening an unchanged undone word keeps it as typed"},
        {"booj source vaay << <j ", "bộ source vaayj ", "editing a word reached across a space stays as typed"},
        {"booj source vaay << <<<<<vaayj ", "bộ source vậy ", "deleting the whole reopened word lets the replacement convert"},
        {"booj source vaay <<<", "bộ source vaa", "third Backspace deletes a letter of the typed keys"},
        {"booj source vaay < ", "bộ source vây ", "space again: the fix stays"},
        {"xin |hello|<s", "xin hells", "after a switch Backspace doesn't reopen xin (was xin heín)"},
        {"heelo!vieejt", "hêloviệt", "a click on a word put back to its keys: the next word gets Telex (was vieejt)"},
        {"his his ", "hí hí ", "a word typed twice is Vietnamese when real text doubles it (D69)"},
        {"his his his ", "hí hí hí ", "and again (D69)"},
        {"his his <,", "hí hí,", "Backspace to add a comma keeps both (D69)"},
        {"test khoongg <<<<<<<<khoong ", "test không ", "retyping after deleting a mistyped word and its space converts without deleting the preceding space"},
        {"test khoongg << ", "test khoong ", "editing a word reached across a space stays as typed"},
        {"server  <khoong ", "server không ", "deleting a second space keeps the word start valid"},
        {"xin err<<<chaof ", "xin chào ", "deleting a mid-word doubled-key switch restores the word start"},
    };
    int fails = 0;
    for (auto& c : cases) { std::string got = type(c.keys, c.scoreEachKey); if (got != c.want) { fails++; printf("FAIL: '%s' -> '%s', want '%s' (%s)\n", c.keys, got.c_str(), c.want, c.why); } }
    // D21 + EN-HIST: finishing a word + space during the 5s manual-switch pause leaves the next word after 5s valid,
    // while a word already mid-typing when 5s expires is still skipped.
    {
        VikeyDriver d; vLanguage = 1; d.resetContext(); std::u16string t;
        auto send = [&](const char* s, double now) {
            for (const char* p = s; *p; p++) {
                VKEdit e = d.press(K(*p), false, now);
                for (int i = 0; i < e.deleteCount && !t.empty(); i++) t.pop_back();
                t += e.text;
            }
        };
        d.manualSwitch(0.0);           // -> EN, paused until t = 5.0
        send("git push ", 2.0);        // finished with a space during pause
        send("rooif ", 6.0);           // after pause expires: converts to "rồi "
        if (t != u"git push rồi ") { fails++; printf("FAIL: pause expired after space: got len %zu\n", t.size()); }

        vLanguage = 1; d.resetContext(); t.clear();
        d.manualSwitch(0.0);           // -> EN, paused until t = 5.0
        send("ve", 4.0);               // mid-word when pause expires
        send("r ", 6.0);               // finishing that in-progress word stays "ver "
        send("rooif ", 6.5);           // the next word converts
        if (t != u"ver rồi ") { fails++; printf("FAIL: pause expired mid-word: got len %zu\n", t.size()); }

        // Pause-excluded word stays excluded if reopened unchanged via Backspace, but deleting it lets a new word convert.
        vLanguage = 1; d.resetContext(); t.clear();
        d.manualSwitch(0.0);
        send("khoong", 4.0);           // mid-word when pause expires
        send(" ", 6.0);                // skipped because it was open at pause expiry
        send("< ", 6.5);               // reopened unchanged: stays excluded
        if (t != u"khoong ") { fails++; printf("FAIL: reopened pause-excluded word converted\n"); }
        send("<<<<<<<chaof ", 7.0);    // delete the whole word and type a new one: converts
        if (t != u"chào ") { fails++; printf("FAIL: replacement after pause-excluded word did not convert\n"); }

        // Pause expiry while cursor is navigated left (D51) still marks the saved open word as paused.
        vLanguage = 1; d.resetContext(); t.clear();
        d.manualSwitch(0.0);
        send("khoong", 4.0);
        d.press(KEY_LEFT, false, 4.5);
        d.press(KEY_RIGHT, false, 6.0); // pause expired while navigated left
        send(" ", 6.5);                 // must stay "khoong "
        if (t != u"khoong ") { fails++; printf("FAIL: pause expired during left-arrow nav converted\n"); }

        // Very long overflow (> 65535 extra chars) does not wrap extraChars in history and corrupt the tail on reopen.
        vLanguage = 1; d.resetContext(); t.clear();
        d.manualSwitch(0.0);
        send("khoong", 6.0);
        for (int i = 0; i < 24; i++) { VKEdit e = d.press(KEY_A, false, 6.0); t += e.text; }
        for (int i = 0; i < 65536; i++) { VKEdit e = d.press(KEY_B, false, 6.0); t += e.text; }
        send(" ", 6.0);
        for (int i = 0; i < 31; i++) { VKEdit e = d.press(KEY_DELETE, false, 6.0); for (int j = 0; j < e.deleteCount && !t.empty(); j++) t.pop_back(); }
        send("khoong ", 6.0);
        if (t.size() < 8 || t.substr(t.size() - 8) != u"bkhoong ") {
            fails++; printf("FAIL: >65535 overflow corrupted tail on reopen\n");
        }

        // Shift+Space is treated as a regular space delimiter, preserving look-back context (D22).
        vLanguage = 0; d.resetContext(); t.clear();
        send("the", 6.0);
        {
            VKEdit e = d.press(KEY_SPACE, true, 6.0);
            for (int i = 0; i < e.deleteCount && !t.empty(); i++) t.pop_back();
            t += e.text;
        }
        send("theme ", 6.0);
        if (t != u"the theme " || vLanguage != 0) { fails++; printf("FAIL: Shift+Space broke look-back context\n"); }
    }
    printf("undo after fix, switch, click: %s\n", fails ? "FAIL" : "ok");
    return fails ? 1 : 0;
}
