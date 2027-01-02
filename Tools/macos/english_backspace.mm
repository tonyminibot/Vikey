// Verifies English-mode Backspace history and zero Accessibility text reads in VikeyCore.mm.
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
static int axTextReads = 0;

@interface EBAppFixture : NSObject
@property(nonatomic, copy) NSString* bundleIdentifier;
@property(nonatomic) pid_t processIdentifier;
@end
@implementation EBAppFixture
@end

// Stub Accessibility: verify Vikey never reads field text or selection during English-mode Backspace handling.
AXUIElementRef AXUIElementCreateSystemWide(void) {
    return (AXUIElementRef)CFRetain((__bridge CFTypeRef)@"system-wide");
}

AXError AXUIElementSetMessagingTimeout(AXUIElementRef, float) { return kAXErrorSuccess; }

AXError AXUIElementCopyAttributeValue(AXUIElementRef, CFStringRef attribute, CFTypeRef*) {
    if (CFEqual(attribute, kAXFocusedApplicationAttribute)) return kAXErrorNoValue;
    if (CFEqual(attribute, kAXSelectedTextRangeAttribute) || CFEqual(attribute, kAXValueAttribute)) {
        axTextReads++;
    }
    return kAXErrorAttributeUnsupported;
}

AXError AXUIElementCopyParameterizedAttributeValue(AXUIElementRef, CFStringRef attribute, CFTypeRef, CFTypeRef*) {
    if (CFEqual(attribute, kAXStringForRangeParameterizedAttribute)) axTextReads++;
    return kAXErrorAttributeUnsupported;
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

        // 2. Editing a reopened word across a space does not auto-convert (autocorrect safety & D69).
        editor.string = @""; [VikeyCore resetTyping]; vLanguage = 1;
        typeSeq("test khoongg << ");
        passed &= expectResult("Editing reopened word across space stays as typed", @"test khoong ");

        // 3. Deleting an extra space or stray digit/punctuation restores the word-start boundary.
        editor.string = @""; [VikeyCore resetTyping]; vLanguage = 1;
        typeSeq("server  <khoong ");
        passed &= expectResult("Deleting extra space keeps valid word start", @"server không ");

        editor.string = @""; [VikeyCore resetTyping]; vLanguage = 1;
        typeSeq("server 1<khoong ");
        passed &= expectResult("Deleting stray digit keeps valid word start", @"server không ");

        // 4. Backspacing past unknown pre-existing text stays conservative without reading field text via Accessibility.
        axTextReads = 0;
        editor.string = @"hello world";
        editor.selectedRange = NSMakeRange(editor.string.length, 0);
        [VikeyCore resetTyping]; vLanguage = 0;
        typeSeq("<<<<<khoong ");
        bool noAxOk = axTextReads == 0 && [editor.string isEqualToString:@"hello khoong "];
        printf("%s No Accessibility text read on unknown boundary: reads=%d, got '%s'\n",
               noAxOk ? "PASS" : "FAIL", axTextReads, editor.string.UTF8String);
        passed &= noAxOk;

        return passed ? 0 : 1;
    }
}
