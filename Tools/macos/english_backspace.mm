// Verifies English-mode Backspace history and Accessibility caret-boundary fallback in VikeyCore.mm.
#import <Cocoa/Cocoa.h>
#import <objc/runtime.h>
#include "Engine.h"

extern "C" {
    void VikeyInit();
    CGEventRef VikeyEventCallback(CGEventTapProxy, CGEventType, CGEventRef, void*);
}

@interface VikeyCore : NSObject
+ (void)resetTyping;
@end

extern int vPerformLayoutCompat;

static NSTextView* editor;
static bool simulateSecureField = false;
static int axTextReads = 0;

@interface EBAppFixture : NSObject
@property(nonatomic, copy) NSString* bundleIdentifier;
@property(nonatomic) pid_t processIdentifier;
@end
@implementation EBAppFixture
@end

// Stub Accessibility against `editor` so AXCaretAtWordStart exercises the real CFRange + character lookup path.
AXUIElementRef AXUIElementCreateSystemWide(void) {
    return (AXUIElementRef)CFRetain((__bridge CFTypeRef)@"system-wide");
}

AXError AXUIElementSetMessagingTimeout(AXUIElementRef, float) { return kAXErrorSuccess; }

AXError AXUIElementCopyAttributeValue(AXUIElementRef element, CFStringRef attribute, CFTypeRef* value) {
    if (CFEqual(attribute, kAXFocusedApplicationAttribute)) return kAXErrorNoValue;
    if (CFEqual(attribute, kAXFocusedUIElementAttribute)) {
        *value = CFRetain((__bridge CFTypeRef)@"editor-element");
        return kAXErrorSuccess;
    }
    if (CFEqual(attribute, kAXSubroleAttribute)) {
        if (simulateSecureField) {
            *value = CFRetain(kAXSecureTextFieldSubrole);
            return kAXErrorSuccess;
        }
        return kAXErrorAttributeUnsupported;
    }
    if (CFEqual(attribute, kAXSelectedTextRangeAttribute)) {
        axTextReads++;
        NSRange sel = editor.selectedRange;
        CFRange cf = CFRangeMake((CFIndex)sel.location, (CFIndex)sel.length);
        *value = AXValueCreate((AXValueType)kAXValueCFRangeType, &cf);
        return kAXErrorSuccess;
    }
    if (CFEqual(attribute, kAXValueAttribute)) {
        axTextReads++;
        *value = CFRetain((__bridge CFTypeRef)(editor.string ?: @""));
        return kAXErrorSuccess;
    }
    return kAXErrorAttributeUnsupported;
}

AXError AXUIElementCopyParameterizedAttributeValue(AXUIElementRef, CFStringRef attribute, CFTypeRef parameter, CFTypeRef* value) {
    if (CFEqual(attribute, kAXStringForRangeParameterizedAttribute) && CFGetTypeID(parameter) == AXValueGetTypeID()) {
        CFRange r = {0, 0};
        if (AXValueGetValue((AXValueRef)parameter, (AXValueType)kAXValueCFRangeType, &r)) {
            NSString* s = editor.string ?: @"";
            if (r.location >= 0 && r.length >= 0 && (NSUInteger)(r.location + r.length) <= s.length) {
                *value = CFRetain((__bridge CFTypeRef)[s substringWithRange:NSMakeRange((NSUInteger)r.location, (NSUInteger)r.length)]);
                return kAXErrorSuccess;
            }
        }
    }
    return kAXErrorFailure;
}

CFArrayRef CGWindowListCopyWindowInfo(CGWindowListOption, CGWindowID) {
    return (CFArrayRef)CFBridgingRetain(@[]);
}

static void insertText(NSString* text) {
    [editor insertText:text replacementRange:NSMakeRange(NSNotFound, 0)];
}

void CGEventTapPostEvent(CGEventTapProxy, CGEventRef event) {
    if (CGEventGetType(event) != kCGEventKeyDown) return;
    CGKeyCode key = (CGKeyCode)CGEventGetIntegerValueField(event, kCGKeyboardEventKeycode);
    if (key == KEY_DELETE) {
        [editor deleteBackward:nil];
        return;
    }
    UniChar text[20];
    UniCharCount count = 0;
    CGEventKeyboardGetUnicodeString(event, 20, &count, text);
    if (count > 0) insertText([NSString stringWithCharacters:text length:count]);
}

static void sendChar(char c) {
    CGKeyCode key = 0;
    CGEventFlags flags = 0;
    NSString* ch = nil;
    if (c == '<') {
        key = KEY_DELETE;
    } else if (c == '{') {
        key = KEY_LEFT;
    } else if (c == '}') {
        key = KEY_RIGHT;
    } else {
        bool upper = (c >= 'A' && c <= 'Z');
        char lc = upper ? (char)(c + 32) : c;
        switch (lc) {
            case 'a': key = KEY_A; break; case 'b': key = KEY_B; break; case 'c': key = KEY_C; break;
            case 'd': key = KEY_D; break; case 'e': key = KEY_E; break; case 'f': key = KEY_F; break;
            case 'g': key = KEY_G; break; case 'h': key = KEY_H; break; case 'i': key = KEY_I; break;
            case 'j': key = KEY_J; break; case 'k': key = KEY_K; break; case 'l': key = KEY_L; break;
            case 'm': key = KEY_M; break; case 'n': key = KEY_N; break; case 'o': key = KEY_O; break;
            case 'p': key = KEY_P; break; case 'q': key = KEY_Q; break; case 'r': key = KEY_R; break;
            case 's': key = KEY_S; break; case 't': key = KEY_T; break; case 'u': key = KEY_U; break;
            case 'v': key = KEY_V; break; case 'w': key = KEY_W; break; case 'x': key = KEY_X; break;
            case 'y': key = KEY_Y; break; case 'z': key = KEY_Z; break; case ' ': key = KEY_SPACE; break;
            case '.': key = KEY_DOT; break; case ',': key = KEY_COMMA; break; case '-': key = KEY_MINUS; break;
            case '1': key = KEY_1; break;
            default: return;
        }
        if (upper) flags |= kCGEventFlagMaskShift;
        ch = [NSString stringWithFormat:@"%c", c];
    }
    CGEventSourceRef source = CGEventSourceCreate(kCGEventSourceStateHIDSystemState);
    CGEventRef event = CGEventCreateKeyboardEvent(source, key, true);
    CGEventSetFlags(event, flags);
    if (VikeyEventCallback(nullptr, kCGEventKeyDown, event, nullptr)) {
        if (c == '<') [editor deleteBackward:nil];
        else if (c == '{') [editor moveLeft:nil];
        else if (c == '}') [editor moveRight:nil];
        else if (ch) insertText(ch);
    }
    CFRelease(event);
    CFRelease(source);
}

static void typeSeq(const char* seq) {
    for (const char* p = seq; *p; p++) sendChar(*p);
}

static bool expectResult(const char* name, NSString* want) {
    bool ok = [editor.string isEqualToString:want];
    printf("%s %s: expected '%s', got '%s'\n", ok ? "PASS" : "FAIL", name, want.UTF8String, editor.string.UTF8String);
    return ok;
}

int main() {
    @autoreleasepool {
        [NSApplication sharedApplication];
        method_setImplementation(class_getInstanceMethod(NSUserDefaults.class, @selector(setObject:forKey:)),
                                 imp_implementationWithBlock(^(id, id, NSString*) {}));
        method_setImplementation(class_getInstanceMethod(NSUserDefaults.class, @selector(setInteger:forKey:)),
                                 imp_implementationWithBlock(^(id, NSInteger, NSString*) {}));
        editor = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 400, 36)];
        EBAppFixture* app = [EBAppFixture new];
        app.bundleIdentifier = @"com.apple.TextEdit";
        app.processIdentifier = 500;
        method_setImplementation(class_getInstanceMethod(NSWorkspace.class, @selector(frontmostApplication)),
                                 imp_implementationWithBlock(^id(NSWorkspace*) { return app; }));
        method_setImplementation(class_getClassMethod(NSRunningApplication.class, @selector(runningApplicationsWithBundleIdentifier:)),
                                 imp_implementationWithBlock(^NSArray*(id, NSString*) { return @[]; }));

        VikeyInit();
        vTelexStyle = 0;
        vPerformLayoutCompat = 0;
        vOtherLanguage = 0;
        vAutoSwitchByTyping = 1;
        vFixRecommendBrowser = 0;

        bool passed = true;

        // 1. Delete mistyped Vietnamese word + trailing space after an English word, then retype.
        editor.string = @""; [VikeyCore resetTyping]; vLanguage = 1;
        typeSeq("test khoongg <<<<<<<<khoong ");
        passed &= expectResult("Delete mistyped word after English and retype", @"test không ");

        // 2. Mash extra Backspaces past index 0 of an empty field, then type Vietnamese in English mode.
        editor.string = @""; [VikeyCore resetTyping]; vLanguage = 0;
        typeSeq("hello<<<<<<<<<<khoong ");
        passed &= expectResult("Extra Backspaces at start of field recover via Accessibility", @"không ");

        // 3. Pre-existing text (e.g. clicked or Slack Up-arrow edit): delete last word back to space, then type Vietnamese.
        editor.string = @"hello world";
        editor.selectedRange = NSMakeRange(editor.string.length, 0);
        [VikeyCore resetTyping]; vLanguage = 0;
        typeSeq("<<<<<khoong ");
        passed &= expectResult("Delete pre-existing word back to space and type Vietnamese", @"hello không ");

        // 4. Pre-existing code identifier after dot: delete back to dot, identifier guard must hold.
        editor.string = @"obj.world";
        editor.selectedRange = NSMakeRange(editor.string.length, 0);
        [VikeyCore resetTyping]; vLanguage = 0;
        typeSeq("<<<<<treen ");
        passed &= expectResult("Delete pre-existing suffix back to dot keeps identifier guard", @"obj.treen ");

        // 5. Secure text field (password input): AXCaretAtWordStart must never read text/selection from it.
        simulateSecureField = true;
        axTextReads = 0;
        editor.string = @"hello world";
        editor.selectedRange = NSMakeRange(editor.string.length, 0);
        [VikeyCore resetTyping]; vLanguage = 0;
        typeSeq("<<<<<khoong ");
        simulateSecureField = false;
        bool secureOk = axTextReads == 0 && [editor.string isEqualToString:@"hello khoong "];
        printf("%s Secure text field is never read by Accessibility: reads=%d, got '%s'\n",
               secureOk ? "PASS" : "FAIL", axTextReads, editor.string.UTF8String);
        passed &= secureOk;

        return passed ? 0 : 1;
    }
}
