import importlib.util
from pathlib import Path
import re
import tempfile
import unittest


spec = importlib.util.spec_from_file_location("repo_rules", Path(__file__).with_name("check-repo-rules.py"))
rules = importlib.util.module_from_spec(spec)
spec.loader.exec_module(rules)
SRC = "tweak/Sources/"
ONBOARDING = SRC + "App/Onboarding/Onboarding.h"
VERSIONS = '''#define SGSpotifyMadeFor @"9.2.2"
#define SGSpotifySupportedVersions @[@"9.2.0", SGSpotifyMadeFor]
#define SGSpotifyLikelyWorksVersions @[@"9.2.4"]
'''
IPA = 'IPA ?= $(firstword $(wildcard ipa/Spotify-9.2.2.ipa) $(wildcard ipa/*.ipa))\n'
PIXIE_TOOL = "NativeDownloads/tools/pixie_target.py"
TABLE = "tweak/layout/Library/Application Support/Retrine.bundle/{}/Localizable.strings"
PIXIE_IPA = IPA + f"IPA := $(or $(wildcard $(shell python3 -B {PIXIE_TOOL} --primary-ipa)),$(IPA))\n"


class RepoRulesTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        for file, text in {ONBOARDING: VERSIONS, "Makefile": IPA, "version.txt": "1.2.3-beta.1\n",
                           TABLE.format("en.lproj"): "", "README.md": "", "README.en.md": "", "AGENTS.md": "",
                           ".release-please-manifest.json": '{".": "1.2.3-beta.1"}'}.items():
            self.write(file, text)

    def write(self, file, text):
        path = self.root / file
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)

    def mutations(self, file, valid, *invalid):
        self.write(file, valid)
        self.assertEqual(rules.check(self.root), [])
        for line, text in invalid:
            with self.subTest(file=file, mutation=text):
                self.write(file, text)
                self.assertRegex("\n".join(rules.check(self.root)), rf"(?m)^{re.escape(file)}:{line}: ")
        self.write(file, valid)

    def test_english_key_order_reports_inversion_and_duplicate_at_later_key(self):
        file = TABLE.format("en.lproj")
        a, b = '"settings.a" = "A";', '"settings.b" = "B";'
        self.write(TABLE.format("ko.lproj"), b + "\n" + a)
        self.write(file, a + "\n" + b)
        self.assertEqual(rules.check(self.root), [])
        for later in (a, b):
            with self.subTest(later=later):
                self.write(file, b + "\n\n" + later)
                self.assertRegex("\n".join(rules.check(self.root)),
                                 rf"^{re.escape(file)}:3: .*run scripts/check-strings\.py --sync")

    def test_swipe_handler_rejects_direct_and_implicit_self_capture(self):
        valid = ('__weak typeof(self) weak = self;\n'
                 '[UIContextualAction contextualActionWithStyle:style title:[self title] handler:\n'
                 '^(UIContextualAction *action, UIView *view, void (^done)(BOOL)) {\n'
                 '    typeof(self) page = weak; /* self->_title */\n'
                 '    later(^{ [page show:page->_title]; });\n'
                 '}];\n[self update];')
        self.mutations(SRC + "Shared/Page.m", valid,
                       (5, valid.replace("[page show:", "[self show:")),
                       (5, valid.replace("show:page->_title", "show:_title")))
        promoted = valid.replace("typeof(self) page", "Page *self").replace("[page show:page", "[self show:self")
        self.mutations(SRC + "Shared/Page.m", promoted, (4, promoted.replace("__weak ", "")))

    def test_swipe_handler_cannot_message_a_strong_alias_or_super(self):
        handler = ('__weak Page *page = self;\n'
                   '[UIContextualAction contextualActionWithStyle:style title:nil handler:^(id action, id view, id done) {\n'
                   '    [page refresh];\n}];')
        self.mutations(SRC + "Shared/Page.m", handler,
                       (3, handler.replace("__weak ", "")),
                       (3, handler.replace("[page refresh]", "[super refresh]")))

    def test_promoting_weak_self_does_not_release_an_outer_alias(self):
        handler = ('Page *page = self;\n__weak Page *weak = self;\n'
                   '[UIContextualAction contextualActionWithStyle:style title:nil handler:^(id action, id view, id done) {\n'
                   '    Page *self = weak;\n'
                   '    [self refresh];\n}];')
        self.mutations(SRC + "Shared/Page.m", handler,
                       (5, handler.replace("[self refresh]", "[page refresh]")))

    def test_swipe_handler_can_log_before_promoting_weak_self(self):
        handler = ('__weak Page *weak = self;\n'
                   '[UIContextualAction contextualActionWithStyle:style title:nil handler:^(id action, id view, id done) {\n'
                   '    NSLog(@"Refresh");\n'
                   '    Page *self = weak;\n'
                   '    [self refresh];\n}];')
        self.mutations(SRC + "Shared/Page.m", handler,
                       (3, handler.replace('NSLog(@"Refresh")', '[self log]')),
                       (5, handler.replace('Page *self = weak;', '{ Page *self = weak; [self log]; }')))

    def test_local_links_must_resolve_to_files_in_documentation_root(self):
        self.write("docs/a guide.md", "")
        valid = ('[guide](docs/a%20guide.md#build) [web](https://example.org/guide) [here](#build)\n'
                 '<a href="docs/a%20guide.md">guide</a> [email](mailto:guide@example.org)\n'
                 '`[example](missing.md)`')
        for file in ("README.md", "README.en.md", "AGENTS.md"):
            self.mutations(file, valid, (1, valid.replace("docs/a%20guide.md#build", "docs/removed.md")),
                           (2, valid.replace('href="docs/a%20guide.md"', 'href="docs/"')))

    def test_footnote_checks_inline_link_not_introductory_prose(self):
        doc = "Build instructions.[^build]\n\n[^build]: See [developer guide](AGENTS.md)."
        self.mutations("README.md", doc, (3, doc.replace("AGENTS.md", "docs/tweaks.md")))

    def test_markdown_checks_reference_destinations_outside_code_fences(self):
        for fence in ("~~~", "```"):
            doc = (f"{fence}md\n[guide](docs/tweaks.md)\n[unused]: <docs/tweaks.md>\n{fence}\n"
                   "[build notes][guide]\n  [guide]: <AGENTS.md>")
            self.mutations("README.md", doc, (6, doc.replace("<AGENTS.md>", "docs/tweaks.md")))

    def test_layers_resolve_relative_and_include_root_names(self):
        self.mutations(SRC + "Native/Player/Look.x", '#import "../../Shared/Player/SpeedPitch.h"',
                       (1, '#import "../../Redesigned/Player/Player.h"'), (1, "#include <App/Pages.h>"))
        self.mutations(SRC + "Redesigned/Player/Look.x", '#import "Core/SGPrefs.h"',
                       (1, '#import "../Player/../../Native/Player/Player.h"'))
        header = "../../../NativeDownloads/src/UI/SpotifyPageContract.h"
        self.mutations(SRC + "Settings/SGPage.m", f'#import "{header}"',
                       (1, f'#import "{header.replace("SpotifyPageContract", "DownloadSettings")}"'))
        self.mutations(SRC + "Settings/Other.m", '#import "SGPage.h"', (1, f'#import "{header}"'))

    def test_native_hook_needs_explicit_ctor_and_dominating_gate(self):
        hook = "%hook PlayerView\n- (void)layoutSubviews { %orig; }\n%end\n"
        good = hook + "%ctor { if (SGNativeUI() && enabled()) { %init(Artwork); } }"
        self.mutations(SRC + "Native/Player/Artwork.x", good, (1, hook + "// %ctor {}"),
                       (4, good.replace("&&", "||")), (4, good.replace("SGNativeUI", "SGRedesignedUI")),
                       (4, good.replace("&& enabled()", "&& enabled() ? visible : fallback")),
                       (4, good.replace("; } }", "; } %init; }")),
                       (4, hook + "%ctor { if (enabled()) if (!SGNativeUI()) return; %init; }"))

    def test_manual_hook_install_and_observer_need_a_mode_gate(self):
        good = ("%ctor {\nif (!SGNativeUI()) return;\nif (enabled) installBadgeHooks();\n"
                "[center addObserverForName:Changed object:nil queue:nil usingBlock:refresh];\n}")
        self.mutations(SRC + "Native/Appearance/ExplicitBadge.x", good,
                       (3, good.replace("if (!SGNativeUI()) return;", "")),
                       (4, good.replace("if (!SGNativeUI()) return;", "").replace("if (enabled)", "if (SGNativeUI())")))

    def test_redesign_registration_and_settings_read_do_not_gate_hooks(self):
        register = 'SGRedesignForceFlags(@"album", @{@"album.use_headers": @YES});'
        good = ("%ctor {\n" + register + "\nBOOL chosen = SGFlag(SGRKeyHeader, NO);\n"
                "if (!SGRedesignedUI() || !chosen) return;\n%init(Headers);\n}")
        self.mutations(SRC + "Redesigned/Album/AlbumField.x", good,
                       (5, good.replace("||", "&&")), (2, good.replace(register, "%init;\n" + register)),
                       (2, good.replace(register, "[center addObserver:self selector:changed name:name object:nil];")),
                       (5, good.replace("return;", "{ if (!chosen) return; }")))

    def test_preference_macros_use_their_layer_namespace(self):
        for layer in ("App", "Core", "Native", "Settings", "Shared", "Redesigned"):
            with self.subTest(layer=layer):
                name = "SGRPlayerTintKey" if layer == "Redesigned" else "SGPlayerTintKey"
                prefix = "spotifyglass.redesign." if layer == "Redesigned" else "spotifyglass."
                good = f'#define {name} @"{prefix}player.tint"'
                self.mutations(SRC + layer + "/Player.h", good, (1, good.replace(prefix, "other.")))
        legacy = '#define SGRKeyVisualiserStyle @"spotifyglass.visualizer.shader"'
        self.mutations(SRC + "Redesigned/Player/Player.h", legacy,
                       (1, legacy.replace("Style", "Mode")), (1, legacy.replace("shader", "shaders")))
        private = '#define SGKeyDriverTokenRotated @"vitrine.private.driver.token.rotated"'
        self.mutations(SRC + "Core/SGPrefs.h", private, (1, private.replace("Rotated", "NewToken")))

    def test_hide_preferences_use_the_layer_namespace(self):
        for layer, name, namespace in (("Native", "SGHideAlbumExplore", "spotifyglass."),
                                       ("Redesigned", "SGRHideAlbumExplore", "spotifyglass.redesign.")):
            good = f'#define {name} @"{namespace}album.explore"'
            self.mutations(SRC + layer + "/Album/Album.h", good, (1, good.replace(namespace, "")))

    def test_native_named_keys_copied_to_redesign_need_redesign_namespace(self):
        for name in ("SGHideAlbumExplore", "SGKeyAlbumExplore"):
            good = f'#define {name} @"spotifyglass.redesign.album.explore"'
            self.mutations(SRC + "Redesigned/Album/Album.h", good, (1, good.replace(".redesign", "")))

    def test_cross_thread_observers_use_nil_for_direct_and_aliased_names(self):
        self.write(SRC + "Shared/Notices.h", "#define ROUTE_CHANGE AVAudioSessionRouteChangeNotification")
        prefix = ('#import "Notices.h"\nvoid observe(void) {\n'
                  'NSNotificationName route = ROUTE_CHANGE;\n')
        for name in ("NSUserDefaultsDidChangeNotification", "route"):
            good = prefix + f"[center addObserverForName:{name} object:nil\nqueue:nil usingBlock:changed];\n}}"
            self.mutations(SRC + "Shared/Observer.m", good,
                           (5, good.replace("queue:nil", "queue:[NSOperationQueue mainQueue]")),
                           (5, good.replace("queue:nil", "queue:NSOperationQueue.mainQueue")))
        loop = (prefix + "for (NSString *name in @[route, DidResume]) {\n"
                "[center addObserverForName:name object:nil queue:nil usingBlock:changed]; }\n"
                "for (NSString *name in @[DidResume]) {\n"
                "[center addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:onMain]; }}")
        self.mutations(SRC + "Shared/Observer.m", loop, (5, loop.replace("queue:nil", "queue:workQueue")))

    def test_observer_with_nil_name_cannot_wait_for_main(self):
        good = "[center addObserverForName:nil object:nil queue:nil usingBlock:changed];"
        self.mutations(SRC + "Shared/Notices.m", good, (1, good.replace("queue:nil", "queue:NSOperationQueue.mainQueue")))

    def test_conditional_cross_thread_name_reaches_observer(self):
        observe = "[center addObserverForName:name object:nil queue:[NSOperationQueue mainQueue] usingBlock:changed];"
        good = ("void start(void) {\nNSNotificationName name = DidResume;\n"
                "if (audio) { NSNotificationName name = AVAudioSessionRouteChangeNotification; watch(name); }\n"
                "else { name = DidPause; }\n" + observe + "\n}")
        self.mutations(SRC + "Shared/Notices.m", good, (5, good.replace("{ NSNotificationName name", "{ name")),
                       (5, good.replace("name = DidPause", "name = NSUserDefaultsDidChangeNotification")))

    def test_else_observer_does_not_see_if_only_assignment(self):
        observe = "[center addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:refresh];"
        for arm in ("{ name = AVAudioSessionRouteChangeNotification; }", "name = AVAudioSessionRouteChangeNotification;"):
            good = ("void start(BOOL audio) {\nNSNotificationName name = UIApplicationDidBecomeActiveNotification;\n"
                    f"if (audio) {arm} else {{\n{observe}\n}}\n}}")
            self.mutations(SRC + "Shared/Notices.m", good,
                           (6, good.replace("\n}\n}", f"\n}}\n{observe}\n}}")),
                           (4, good.replace("UIApplicationDidBecomeActiveNotification", "NSUserDefaultsDidChangeNotification")))

    def test_gui_failures_do_not_crash_but_cli_probes_can_assert(self):
        self.write("harness/audio/probe.c", "#include <assert.h>\nint main(void) { assert(measure()); }")
        for ext, calls in (("m", ["NSAssert(ok, msg)", "NSCAssert(ok, msg)", "abort()"]),
                           ("mm", ["assert(ok)", "__builtin_trap()"]), ("swift", ['fatalError("lost")'])):
            good = '// abort();\n' + ('let msg = "fatalError()"' if ext == "swift" else 'NSString *msg = @"assert(ok)";')
            self.mutations("harness/ui/check." + ext, good, *((3, good + "\n" + c) for c in calls))

    def test_gui_included_header_reports_failures_without_crashing(self):
        self.write("harness/album/main.m", '#import "checks.h"')
        self.write("harness/album/checks.h", '#include "../player/playing-ink-check.h"')
        self.write("harness/audio/probe.c", '#include "probe.h"')
        self.write("harness/audio/probe.h", "static void run(void) { assert(measure()); }")
        good = "static void checkInk(void) { HARNESS_CHECK(hasInk()); }"
        self.mutations("harness/player/playing-ink-check.h", good, (1, good.replace("HARNESS_CHECK", "assert")))

    def test_harness_failure_handler_itself_must_not_crash(self):
        self.write("harness/album/check.mm", '#import "../harness-fail.h"\nvoid check() { HARNESS_FAIL(@"missing"); }')
        good = 'static void HarnessFail(NSString *message) {\nNSLog(@"%@", message);\nexit(1);\n}'
        self.mutations("harness/harness-fail.h", good, (3, good.replace("exit(1)", "abort()")))

    def test_stage_calls_are_sing_only_not_all_of_speed_pitch(self):
        decl = "void SGPlayerSetStage(SGPlayerStage stage)"
        self.write(SRC + "Shared/Player/SpeedPitch.h", decl + ";")
        self.write(SRC + "Shared/Sing/Sing.x", "void install(void) { SGPlayerSetStage(singStage); }")
        good = decl + " { setStage(stage); }"
        self.mutations(SRC + "Shared/Player/SpeedPitch.x", good,
                       (2, good + "\nvoid reset(void) { SGPlayerSetStage(NULL); }"))
        self.mutations(SRC + "Shared/Lossless/Pipeline.m", "void start(void) { attachWriter(); }",
                       (1, "void start(void) { SGPlayerSetStage(writerStage); }"))

    def test_display_link_uses_frame_rate_range(self):
        good = "/* link.preferredFramesPerSecond = 60; */\nlink.preferredFrameRateRange = screenRange;"
        self.mutations(SRC + "Shared/Artwork/Animator.m", good, (2, good.replace("preferredFrameRateRange = screenRange",
                                                                                 "preferredFramesPerSecond = fps")))

    def test_display_link_setter_cannot_cap_frame_rate(self):
        good = 'if ([link respondsToSelector:@selector(setPreferredFramesPerSecond:)]) [link setPreferredFrameRateRange:range];'
        self.mutations(SRC + "Shared/Artwork/Animator.m", good,
                       (1, good.replace("setPreferredFrameRateRange:range", "setPreferredFramesPerSecond:60")))

    def test_dynamic_alloc_bridges_the_init_result_not_an_unrelated_object(self):
        good = ("id make(Class cls) {\nvoid *raw = ((void *(*)(Class, SEL))objc_msgSend)(cls, @selector(alloc));\n"
                "void *obj = ((void *(*)(void *, SEL))objc_msgSend)(raw, @selector(init));\n"
                "return CFBridgingRelease(obj);\n}")
        self.mutations(SRC + "Shared/Navigation/Links.x", good,
                       (2, good.replace("void *raw = ((void *", "id raw = ((id ")),
                       (2, good.replace("void *obj = ((void *(*)(void *", "id obj = ((id (*)(id")),
                       (2, good.replace("CFBridgingRelease(obj)", "(__bridge id)obj")),
                       (2, good.replace("CFBridgingRelease(obj)", "CFBridgingRelease(raw)")))
        self.mutations(SRC + "Shared/Navigation/Links.x", good.replace("void *obj =", "raw =").replace("Release(obj)", "Release(raw)"),
                       (2, good.replace("@selector(init)", "@selector(description)")))

    def test_alloc_selector_variable_and_braced_early_return(self):
        for select in ("@selector(alloc)", 'sel_registerName("alloc")'):
            good = (f"id make(Class cls) {{\nSEL create = {select};\n"
                    "void *raw = ((void *(*)(Class, SEL))objc_msgSend)(cls, create);\n"
                    "if (!raw) { return nil; }\n"
                    "raw = ((void *(*)(void *, SEL))objc_msgSend)(raw, @selector(init));\n"
                    "return CFBridgingRelease(raw);\n}")
            self.mutations(SRC + "Shared/Navigation/Links.x", good,
                           (3, good.replace("void *raw = ((void *", "id raw = ((id ")),
                           (3, good.replace("CFBridgingRelease(raw)", "(__bridge id)raw")))

    def test_conditionally_cached_alloc_selector_stays_outside_arc(self):
        for alloc in ("@selector(alloc)", 'sel_registerName("alloc")'):
            good = ("id make(Class cls) {\nstatic SEL create;\n" + f"if (!create) {{ create = {alloc}; }}\n"
                    "void *raw = ((void *(*)(Class, SEL))objc_msgSend)(cls, create);\n"
                    "return CFBridgingRelease(((void *(*)(void *, SEL))objc_msgSend)(raw, @selector(init)));\n}")
            self.mutations(SRC + "Shared/Navigation/Links.x", good,
                           (4, good.replace("void *raw = ((void *", "id raw = ((id ")))

    def test_alert_style_applies_to_the_instance_presented(self):
        make = 'UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:nil preferredStyle:style];'
        show = "[owner presentViewController:alert animated:YES completion:done];"
        good = f"void show(void) {{\n{make}\nSGPresentDark(alert);\n{show}\n}}"
        self.mutations(SRC + "App/ModPage.m", good, (4, good.replace("SGPresentDark(alert);", "")),
                       (4, good.replace("SGPresentDark(alert);", "SGPresentDark(owner);")),
                       (4, good.replace("SGPresentDark(alert);", "if (flag) { SGPresentDark(alert); }")),
                       (4, good.replace("SGPresentDark(alert);", "alert.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;")))

    def test_release_manifest_must_match_prerelease(self):
        self.mutations(".release-please-manifest.json", '{".": "1.2.3-beta.1"}', (1, '{".": "1.2.3"}'))

    def test_mod_navigation_fallback_is_styled_not_host_navigation(self):
        good = ("void show(UIViewController *owner, UIViewController *page) {\n"
                "UINavigationController *nav = SAPFallbackPageStack(page);\nSGPresentDark(nav);\n"
                "[owner presentViewController:nav animated:YES completion:nil];\n}")
        for creation in ("SAPFallbackPageStack(page)", "[[UINavigationController alloc] initWithRootViewController:page]"):
            wrapped = good.replace("SAPFallbackPageStack(page)", creation)
            self.mutations(SRC + "Settings/SGPage.m", wrapped, (4, wrapped.replace("SGPresentDark(nav);", "")))
        host = good.replace("SAPFallbackPageStack(page)", "page.navigationController").replace("SGPresentDark(nav);", "")
        self.mutations(SRC + "Settings/SGPage.m", host)

    def test_mod_sheet_can_style_itself_in_its_initializer(self):
        show = "[owner presentViewController:[[SGRMeaningSheet alloc] initWithLine:text] animated:YES completion:nil];"
        self.write(SRC + "Redesigned/Lyrics/Menu.m", show)
        ctor = ("@implementation SGRMeaningSheet\n- (instancetype)initWithLine:(NSString *)text {\n"
                "if (!(self = [super init])) return nil;\nSGPresentDark(self);\nreturn self;\n}\n@end")
        self.write(SRC + "Redesigned/Lyrics/MeaningSheet.m", ctor)
        self.mutations(SRC + "Redesigned/Lyrics/Menu.m", show,
                       (1, show.replace("initWithLine:text", "init")), (1, show.replace("SGRMeaningSheet", "SGRSearchSheet")))

    def test_self_guarded_styling_belongs_to_exact_initializer_selector(self):
        ctor = ("@implementation SGTrackSheet\n- (instancetype)initWithTrack:(id)track {\n"
                "self = [super init];\nif (self) { SGPresentDark(self); }\nreturn self;\n}\n"
                "- (instancetype)initWithTrack:(id)track title:(NSString *)title { return [super init]; }\n@end")
        self.write(SRC + "Shared/TrackSheet.m", ctor)
        show = ("SGTrackSheet *sheet = [[SGTrackSheet alloc] initWithTrack:[library trackForURI:uri]];\n"
                "[owner presentViewController:sheet animated:YES completion:nil];")
        self.mutations(SRC + "Shared/PlayerMenu.m", show,
                       (2, show.replace("trackForURI:uri]]", "trackForURI:uri] title:name]")))

    def test_unstyled_early_controller_return_prevents_initializer_exemption(self):
        good = ("@implementation SGTrackSheet\n- (instancetype)initWithTrack:(id)track {\n"
                "self = [super init];\nif (self) { if (!track) return nil; SGPresentDark(self); }\n"
                "return self;\n}\n@end\nvoid show(id owner, id track) {\n"
                "[owner presentViewController:[[SGTrackSheet alloc] initWithTrack:track] animated:YES completion:nil];\n}")
        self.mutations(SRC + "Shared/TrackSheet.m", good,
                       (9, good.replace("if (!track) return nil;", "if (!track) return self;")))

    def test_callback_return_does_not_exit_sheet_initializer(self):
        sheet = SRC + "Shared/TrackSheet.m"
        menu = SRC + "Shared/PlayerMenu.m"
        show = "[owner presentViewController:[[SGTrackSheet alloc] initWithTrack:track] animated:YES completion:nil];"
        self.write(menu, "void show(id owner, id track) {\n" + show + "\n}")
        for signature in ("^", "^(void)", "^void(void)"):
            with self.subTest(signature=signature):
                good = ("@implementation SGTrackSheet\n- (instancetype)initWithTrack:(id)track {\n"
                        "if ((self = [super init])) {\n"
                        f"_refresh = {signature}{{ if (!track) return; [track refresh]; }};\n"
                        "SGPresentDark(self);\n}\nreturn self;\n}\n@end")
                self.write(sheet, good)
                self.assertEqual(rules.check(self.root), [])
                self.write(sheet, good.replace("SGPresentDark(self);", "if (!track) return self;\nSGPresentDark(self);"))
                self.assertRegex("\n".join(rules.check(self.root)), rf"(?m)^{re.escape(menu)}:2: ")

    def test_successful_super_init_assignment_guards_self_styling(self):
        assignment = "self = [super initWithNibName:nil bundle:nil]"
        for condition in (assignment, f"({assignment})"):
            good = ("@implementation SGTrackSheet\n- (instancetype)initWithTrack:(id)track {\n"
                    f"if ({condition}) {{ SGPresentDark(self); }}\nreturn self;\n}}\n@end\n"
                    "void show(id owner, id track) {\n"
                    "[owner presentViewController:[[SGTrackSheet alloc] initWithTrack:track] animated:YES completion:nil];\n}")
            self.mutations(SRC + "Shared/TrackSheet.m", good,
                           (8, good.replace(f"if ({condition})", f"if (({assignment}) && track)")))

    def test_supported_and_likely_working_versions_are_disjoint(self):
        self.mutations(ONBOARDING, VERSIONS, (1, VERSIONS.replace('@"9.2.4"', '@"9.2.2"')),
                       (1, VERSIONS.replace(", SGSpotifyMadeFor", "")))

    def test_first_ipa_choice_is_the_release_base(self):
        self.mutations("Makefile", IPA, (1, IPA.replace("Spotify-9.2.2", "Spotify-9.2.4")),
                       (1, IPA.replace("ipa/Spotify-9.2.2.ipa) $(wildcard ipa/*.ipa",
                                       "ipa/*.ipa) $(wildcard ipa/Spotify-9.2.2.ipa")))

    def test_pixie_primary_profile_matches_release_base(self):
        cli = ('from pathlib import Path\nimport sys\n'
               'if sys.argv[1:] != ["--primary-ipa"]: raise SystemExit(2)\n'
               'version = "9.2.2"\nprint(Path("ipa") / f"Spotify-{version}.ipa")\n')
        self.write("Makefile", PIXIE_IPA)
        self.mutations(PIXIE_TOOL, cli, (1, cli.replace("9.2.2", "9.2.4")))

    def test_missing_referenced_pixie_profile_tool_is_reported(self):
        self.write("Makefile", PIXIE_IPA)
        self.write(PIXIE_TOOL, 'print("ipa/Spotify-9.2.2.ipa")')
        self.assertEqual(rules.check(self.root), [])
        (self.root / PIXIE_TOOL).unlink()
        self.assertRegex("\n".join(rules.check(self.root)), r"Makefile:2: .*missing .*pixie_target\.py")

    def test_tweak_only_checks_tweak_rules_and_skips_harness_and_docs(self):
        self.write("README.md", "[broken](docs/missing.md)\n")
        self.write("harness/ui/check.m", "void run(void) { abort(); }\n")
        self.assertEqual(rules.check(self.root, tweak_only=True), [])
        full = "\n".join(rules.check(self.root))
        self.assertRegex(full, r"(?m)^README\.md:1: ")
        self.assertRegex(full, r"(?m)^harness/ui/check\.m:1: ")
        self.write(SRC + "Core/Bad.h", '#import "App/Pages.h"\n')
        tweak_only = "\n".join(rules.check(self.root, tweak_only=True))
        self.assertRegex(tweak_only, rf"(?m)^{re.escape(SRC + 'Core/Bad.h')}:1: ")
        self.assertNotIn("README.md", tweak_only)
        self.assertNotIn("harness/ui/check.m", tweak_only)

    def test_check_strings_literals_handles_comments_chars_escapes_and_adjacent_joins(self):
        literals = rules.STRINGS["literals"]
        sample = (
            '// @"commented"\n'
            '/* @"block" */\n'
            "char q = '\"'; char sq = '\\'';\n"
            'NSString *a = @"hello \\"world\\"\\\\";\n'
            'NSString *b = @"part1"   " part2";\n'
            'NSString *c = @"left" /* sep */ @"right";\n'
        )
        found = [(sample.count("\n", 0, s) + 1, raw) for s, _, raw in literals(sample)]
        self.assertEqual(found, [
            (4, 'hello \\"world\\"\\\\'),
            (5, 'part1 part2'),
            (6, 'left'),
            (6, 'right'),
        ])


class CheckStringsPlistFallbackTests(unittest.TestCase):
    VALID = (
        '<?xml version="1.0" encoding="UTF-8"?>\n'
        '<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" '
        '"http://www.apple.com/DTDs/PropertyList-1.0.dtd">\n'
        '<plist version="1.0">\n'
        '<dict>\n'
        '\t<key>CFBundleIdentifier</key>\n'
        '\t<string>com.retrine.tweak.resources</string>\n'
        '</dict>\n'
        '</plist>\n'
    )

    def _lint(self, content):
        with tempfile.TemporaryDirectory() as td:
            path = Path(td) / "Info.plist"
            path.write_bytes(content if isinstance(content, bytes) else content.encode("utf-8"))
            rules.STRINGS["lint_plist_fallback"](str(path))

    def test_accepts_valid_info_plist(self):
        self._lint(self.VALID)
        with_scalars = self.VALID.replace(
            "</dict>",
            "\t<key>N</key><integer>42</integer>\n"
            "\t<key>Padded</key><integer>0042</integer>\n"
            "\t<key>Hex</key><integer>0x2a</integer>\n"
            "\t<key>MaxU64</key><integer>18446744073709551615</integer>\n"
            "\t<key>MinI64</key><integer>-9223372036854775808</integer>\n"
            "\t<key>F</key><real>1.5</real>\n"
            "\t<key>NaN</key><real>nan</real>\n"
            "\t<key>Inf</key><real>+infinity</real>\n"
            "\t<key>D</key><date>2025-01-01T00:00:00Z</date>\n"
            "\t<key>B</key><data>YWJj</data>\n"
            "\t<key>T</key><true/>\n"
            "</dict>",
        )
        self._lint(with_scalars)

    def test_rejects_invalid_plist_structure_without_plutil(self):
        bad_cases = {
            "unknown-root-tag": self.VALID.replace("<plist ", "<plst ").replace("</plist>", "</plst>"),
            "unknown-inner-tag": self.VALID.replace("<string>", "<strng>").replace("</string>", "</strng>"),
            "odd-dict-children": self.VALID.replace("\t<string>com.retrine.tweak.resources</string>\n", ""),
            "non-key-in-dict": self.VALID.replace("<key>CFBundleIdentifier</key>", "<string>CFBundleIdentifier</string>"),
            "non-dict-root": self.VALID.replace("<dict>\n\t<key>CFBundleIdentifier</key>\n\t<string>com.retrine.tweak.resources</string>\n</dict>", "<array/>"),
            "underscore-integer": self.VALID.replace("<string>com.retrine.tweak.resources</string>", "<integer>1_000</integer>"),
            "trailing-space-integer": self.VALID.replace("<string>com.retrine.tweak.resources</string>", "<integer>42 </integer>"),
            "trailing-newline-integer": self.VALID.replace("<string>com.retrine.tweak.resources</string>", "<integer>42\n</integer>"),
            "overflow-integer": self.VALID.replace("<string>com.retrine.tweak.resources</string>", "<integer>18446744073709551616</integer>"),
            "underflow-integer": self.VALID.replace("<string>com.retrine.tweak.resources</string>", "<integer>-9223372036854775809</integer>"),
            "underscore-real": self.VALID.replace("<string>com.retrine.tweak.resources</string>", "<real>1_000.5</real>"),
            "trailing-space-real": self.VALID.replace("<string>com.retrine.tweak.resources</string>", "<real>1.5 </real>"),
            "signed-nan-real": self.VALID.replace("<string>com.retrine.tweak.resources</string>", "<real>+nan</real>"),
            "trailing-garbage-date": self.VALID.replace("<string>com.retrine.tweak.resources</string>", "<date>2025-01-01T00:00:00Zoops</date>"),
            "trailing-space-date": self.VALID.replace("<string>com.retrine.tweak.resources</string>", "<date>2025-01-01T00:00:00Z </date>"),
            "leading-space-date": self.VALID.replace("<string>com.retrine.tweak.resources</string>", "<date> 2025-01-01T00:00:00Z</date>"),
            "invalid-base64-data": self.VALID.replace("<string>com.retrine.tweak.resources</string>", "<data>not!base64</data>"),
            "malformed-xml": "<plist><broken>",
            "non-plist-text": "not a plist",
        }
        expected = (
            ValueError,
            rules.STRINGS["ET"].ParseError,
            rules.STRINGS["plistlib"].InvalidFileException,
            rules.STRINGS["ExpatError"],
        )
        for name, payload in bad_cases.items():
            with self.subTest(case=name):
                with self.assertRaises(expected):
                    self._lint(payload)

    def test_main_exits_nonzero_on_invalid_root_tag_when_plutil_missing(self):
        import io, runpy, shutil
        from contextlib import redirect_stderr, redirect_stdout
        with tempfile.TemporaryDirectory() as td:
            bundle = Path(td) / "Retrine.bundle"
            shutil.copytree(Path(__file__).resolve().parent.parent / "tweak/layout/Library/Application Support/Retrine.bundle", bundle)
            info = bundle / "Info.plist"
            info.write_text(info.read_text(encoding="utf-8").replace("<plist ", "<plst ").replace("</plist>", "</plst>"), encoding="utf-8")
            mod = runpy.run_path(str(Path(__file__).with_name("check-strings.py")))
            g = mod["main"].__globals__
            g["BUNDLE"] = str(bundle)
            g["problems"].clear()
            orig_which = g["shutil"].which
            g["shutil"].which = lambda _name: None
            err = io.StringIO()
            try:
                with redirect_stdout(io.StringIO()), redirect_stderr(err):
                    with self.assertRaises(SystemExit) as ctx:
                        mod["main"]()
            finally:
                g["shutil"].which = orig_which
            self.assertEqual(ctx.exception.code, 1)
            self.assertIn("invalid plist", err.getvalue())


if __name__ == "__main__":
    unittest.main()
