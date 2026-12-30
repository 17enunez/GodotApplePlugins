//
//  BudgetBankNative.swift
//  BudgetBank fork of GodotApplePlugins
//
//  Native iOS features BudgetBank needs that the upstream modules don't have.
//  Godot side: res://scripts/StateManager/Native.gd (the only caller).
//

import Foundation
import SwiftGodotRuntime
#if os(iOS)
import UIKit
import StoreKit
import ObjectiveC
#endif
#if os(iOS) && canImport(LinkKit)
import LinkKit   // Plaid Link SDK (iOS only; Package.swift adds it for iOS)
import WebKit    // PlaidLinkHost: find Link's web view to dismiss the keyboard
#endif

@Godot
class BudgetBankNative: RefCounted, @unchecked Sendable {
    /// The space-bar trackpad on the iOS keyboard moved the caret. Offsets are
    /// in characters (Unicode scalars, like Godot's String); length > 0 = selection.
    @Signal("column", "length")
    var keyboard_caret_moved: SignalWithArguments<Int, Int>

    /// Plaid Link connected a bank. `public_token` goes to the server
    /// (plaid-exchange-token, with the session_id from plaid-link-token).
    /// `metadata` is a text dump of Plaid's metadata, for logging only.
    @Signal("public_token", "metadata")
    var plaid_link_success: SignalWithArguments<String, String>

    /// Plaid Link closed without connecting. `error_code` is empty when the
    /// player just closed it; otherwise Plaid's code and message.
    @Signal("error_code", "error_message", "metadata")
    var plaid_link_exit: SignalWithArguments<String, String, String>

    /// Smoke test: returns "pong" when the module is loaded.
    @Callable
    func ping() -> String {
        return "pong"
    }

    /// Asks iOS to show the App Store review prompt. iOS decides whether it
    /// actually appears (at most a few times a year); nothing elsewhere.
    @Callable
    func request_review() {
#if os(iOS)
        MainActor.assumeIsolated {
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            guard let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first else {
                return
            }
            AppStore.requestReview(in: scene)
        }
#endif
    }

    /// Opens Plaid Link inside a part of the screen: the game draws a popup
    /// around it (scripts/UI/plaid_popup.gd). x, y, w and h are shares of the
    /// screen (0-1). Everything outside stays the game's, its red X too.
    /// False when Link can't open. iOS only.
    @Callable
    func open_plaid_link(link_token: String, x: Double, y: Double, w: Double, h: Double) -> Bool {
#if os(iOS) && canImport(LinkKit)
        return MainActor.assumeIsolated {
            self.openPlaidLink(token: link_token, area: CGRect(x: x, y: y, width: w, height: h))
        }
#else
        return false
#endif
    }

    /// The popup moved or the screen turned: same shares as open_plaid_link.
    @Callable
    func move_plaid_link(x: Double, y: Double, w: Double, h: Double) {
#if os(iOS) && canImport(LinkKit)
        MainActor.assumeIsolated {
            BudgetBankNative.plaidWindow?.area = CGRect(x: x, y: y, width: w, height: h)
        }
#endif
    }

    /// Cancels Plaid Link (the popup's red X, log out). Link has no call for
    /// this, so its window goes and whatever it still answers is ignored; a
    /// public token that was never exchanged connects nothing. Sends
    /// plaid_link_exit without an error, like Link's own close button.
    @Callable
    func close_plaid_link() {
#if os(iOS) && canImport(LinkKit)
        MainActor.assumeIsolated {
            if BudgetBankNative.endPlaidLink(BudgetBankNative.plaidFlow) {
                self.plaid_link_exit.emit("", "", "")
            }
        }
#endif
    }

    /// A tap in the game beside Link: closes the keyboard Link has open.
    @Callable
    func close_plaid_keyboard() {
#if os(iOS) && canImport(LinkKit)
        MainActor.assumeIsolated { _ = BudgetBankNative.plaidWindow?.endEditing(true) }
#endif
    }

#if os(iOS) && canImport(LinkKit)
    // LinkKit 7: the session must stay alive for the whole Link flow.
    nonisolated(unsafe) private static var plaidSession: PlaidLinkSession?
    nonisolated(unsafe) private static var plaidWindow: PlaidLinkWindow?
    // Which opening of Link an answer belongs to; a closed one's are ignored.
    nonisolated(unsafe) private static var plaidFlow = 0

    /// Takes Link away. False when that opening was over already.
    @MainActor
    private static func endPlaidLink(_ flow: Int) -> Bool {
        guard flow == plaidFlow, plaidSession != nil else { return false }
        plaidFlow += 1
        plaidSession = nil
        removePlaidWindow()
        return true
    }

    @MainActor
    private static func removePlaidWindow() {
        guard let window = plaidWindow else { return }
        plaidWindow = nil
        window.endEditing(true)
        window.isHidden = true
        window.rootViewController = nil
        gameWindow()?.makeKey()
    }

    @MainActor
    private func openPlaidLink(token: String, area: CGRect) -> Bool {
        guard let game = BudgetBankNative.gameWindow(), let scene = game.windowScene else {
            NSLog("BBNative plaid: no window to open over")
            return false
        }
        _ = BudgetBankNative.endPlaidLink(BudgetBankNative.plaidFlow)
        let flow = BudgetBankNative.plaidFlow
        let target = self
        let configuration = LinkTokenConfiguration(
            token: token,
            onSuccess: { success in
                MainActor.assumeIsolated {
                    guard BudgetBankNative.endPlaidLink(flow) else { return }
                    NSLog("BBNative plaid: success")
                    target.plaid_link_success.emit(success.publicToken, String(describing: success.metadata))
                }
            },
            onExit: { exit in
                MainActor.assumeIsolated {
                    guard BudgetBankNative.endPlaidLink(flow) else { return }
                    let code = exit.error.map { "\($0.errorCode)" } ?? ""
                    let message = exit.error?.errorMessage ?? ""
                    NSLog("BBNative plaid: exit %@", code)
                    target.plaid_link_exit.emit(code, message, String(describing: exit.metadata))
                }
            },
            onEvent: nil,
            onLoad: {}
        )
        do {
            let session = try Plaid.createPlaidLinkSession(configuration: configuration)
            BudgetBankNative.plaidSession = session
            // Link gets a window of its own, over the game's. Inside the game's
            // view its taps would also reach Godot.
            session.open(using: .custom({ linkViewController in
                MainActor.assumeIsolated {
                    guard flow == BudgetBankNative.plaidFlow else { return }
                    let window = PlaidLinkWindow(windowScene: scene)
                    window.area = area
                    window.rootViewController = PlaidLinkHost(
                        content: linkViewController, turnsLike: game.rootViewController)
                    window.makeKeyAndVisible()
                    BudgetBankNative.plaidWindow = window
                }
            }, { _ in
                MainActor.assumeIsolated {
                    if flow == BudgetBankNative.plaidFlow {
                        BudgetBankNative.removePlaidWindow()
                    }
                }
            }))
            return true
        } catch {
            NSLog("BBNative plaid: couldn't create the Link session: %@", "\(error)")
            return false
        }
    }
#endif

#if os(iOS)
    /// Godot's window, never Plaid Link's own.
    @MainActor
    private static func gameWindow() -> UIWindow? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
#if canImport(LinkKit)
        let windows = scenes.flatMap { $0.windows }.filter { !($0 is PlaidLinkWindow) }
#else
        let windows = scenes.flatMap { $0.windows }
#endif
        return windows.first { $0.isKeyWindow } ?? windows.first
    }
#endif

    /// App switcher cover (BudgetBank SECURITY.md D9 / P10, E 2026-12-27).
    /// iOS takes the app switcher picture before Godot can draw another
    /// frame, so Godot's own cover came too late and the picture showed the
    /// budget. This lays a plain view of colour (r, g, b, 0-1) over the whole
    /// window as soon as iOS says the app is leaving the front
    /// (willResignActive: app switcher, Home, Control Center, a system sheet)
    /// and removes it when the app is active again. Returns true when the
    /// observers are on (safe to call more than once; later calls change the
    /// colour). iOS only.
    @Callable
    func install_app_switcher_cover(r: Double, g: Double, b: Double) -> Bool {
#if os(iOS)
        return MainActor.assumeIsolated {
            BudgetBankNative.coverColor = UIColor(red: r, green: g, blue: b, alpha: 1)
            return BudgetBankNative.installCoverOnce()
        }
#else
        return false
#endif
    }

    /// Pauses the cover while a system sheet the game opened is up (Sign in
    /// with Apple: iOS makes the app inactive to show it, and the cover would
    /// put the sheet over a blank screen; E's phone test, 2026-12-27). Going
    /// to the background still covers. The pause also ends by itself the next
    /// time the app is active (the sheet closed), so it can't stick. iOS only.
    @Callable
    func set_app_switcher_cover_paused(paused: Bool) {
#if os(iOS)
        MainActor.assumeIsolated { BudgetBankNative.coverPaused = paused }
#endif
    }

    /// True while the native cover is on screen (for the game's own checks).
    @Callable
    func is_app_switcher_cover_shown() -> Bool {
#if os(iOS)
        return MainActor.assumeIsolated { BudgetBankNative.coverView?.superview != nil }
#else
        return false
#endif
    }

#if os(iOS)
    nonisolated(unsafe) private static var coverColor = UIColor.black
    nonisolated(unsafe) private static var coverView: UIView?
    nonisolated(unsafe) private static var coverObservers: [NSObjectProtocol] = []
    nonisolated(unsafe) private static var coverPaused = false

    @MainActor
    private static func installCoverOnce() -> Bool {
        if !coverObservers.isEmpty {
            return true
        }
        let center = NotificationCenter.default
        coverObservers.append(center.addObserver(
            forName: UIApplication.willResignActiveNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                if !BudgetBankNative.coverPaused {
                    BudgetBankNative.showCover()
                }
            }
        })
        // In the background the app switcher picture is taken: always cover,
        // even while a sheet paused it.
        coverObservers.append(center.addObserver(
            forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { BudgetBankNative.showCover() }
        })
        coverObservers.append(center.addObserver(
            forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                BudgetBankNative.coverPaused = false
                BudgetBankNative.hideCover()
            }
        })
        return true
    }

    /// Over everything in the game's window. Plaid Link has a window of its own
    /// above it: that one is made invisible meanwhile.
    @MainActor
    private static func showCover() {
        guard let window = gameWindow() else {
            return
        }
#if canImport(LinkKit)
        plaidWindow?.alpha = 0   // it is above the game's window; hiding it would lose its keyboard
#endif
        let cover = coverView ?? UIView()
        coverView = cover
        cover.backgroundColor = coverColor
        cover.frame = window.bounds
        cover.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        cover.isUserInteractionEnabled = false
        cover.accessibilityElementsHidden = true
        if cover.superview !== window {
            cover.removeFromSuperview()
            window.addSubview(cover)
        }
        window.bringSubviewToFront(cover)
    }

    @MainActor
    private static func hideCover() {
#if canImport(LinkKit)
        plaidWindow?.alpha = 1
#endif
        coverView?.removeFromSuperview()
    }
#endif

    /// Godot 4.6's hidden keyboard view (GDTKeyboardInputView, a UITextView)
    /// doesn't implement textViewDidChangeSelection:, so caret moves made with
    /// the space-bar trackpad never reach the game. This adds that method to
    /// the class and forwards each move as keyboard_caret_moved on this object.
    /// Returns true if the hook is installed (safe to call more than once).
    @Callable
    func install_keyboard_caret_hook() -> Bool {
#if os(iOS)
        BudgetBankNative.caretTarget = self
        return MainActor.assumeIsolated { BudgetBankNative.installCaretHookOnce() }
#else
        return false
#endif
    }

#if os(iOS)
    nonisolated(unsafe) private static weak var caretTarget: BudgetBankNative?
    nonisolated(unsafe) private static var caretHookInstalled = false

    @MainActor
    private static func installCaretHookOnce() -> Bool {
        if caretHookInstalled {
            return true
        }
        guard let cls = NSClassFromString("GDTKeyboardInputView") else {
            NSLog("BBNative caret: GDTKeyboardInputView class not found")
            return false
        }
        // Path 1: the delegate callback (Godot sets the view as its own delegate).
        let didChange: @convention(block) (UITextView, UITextView) -> Void = { _, textView in
            BudgetBankNative.reportCaret(textView)
        }
        let addedDelegate = class_addMethod(
            cls,
            NSSelectorFromString("textViewDidChangeSelection:"),
            imp_implementationWithBlock(didChange),
            "v@:@"
        )
        // Path 2: override the selection setter itself, in case UIKit never
        // asks the delegate (it can cache what the delegate responds to).
        var addedSetter = false
        let setSel = NSSelectorFromString("setSelectedTextRange:")
        if let superMethod = class_getInstanceMethod(UITextView.self, setSel) {
            typealias SetRangeFn = @convention(c) (AnyObject, Selector, UITextRange?) -> Void
            let callSuper = unsafeBitCast(method_getImplementation(superMethod), to: SetRangeFn.self)
            let setter: @convention(block) (UITextView, UITextRange?) -> Void = { view, range in
                callSuper(view, setSel, range)
                BudgetBankNative.reportCaret(view)
            }
            addedSetter = class_addMethod(cls, setSel, imp_implementationWithBlock(setter), "v@:@")
        }
        // Path 3 (diagnostic): log the space-bar trackpad's own calls, so a
        // device run shows whether iOS sends drags and where they land.
        let addedFloating = addFloatingCursorLogging(to: cls)
        // UITextView may have cached the delegate's answers when Godot set it,
        // before our method existed, so set the same delegate again.
        var refreshed = false
        var sized = false
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows {
                if let tv = findView(of: cls, in: window) {
                    let d = tv.delegate
                    tv.delegate = nil
                    tv.delegate = d
                    refreshed = true
                    sized = giveKeyboardViewALayout(tv)
                }
            }
        }
        NSLog("BBNative caret: delegate hook %d, setter hook %d, delegate refreshed %d, floating log %d, sized %d",
              addedDelegate ? 1 : 0, addedSetter ? 1 : 0, refreshed ? 1 : 0,
              addedFloating ? 1 : 0, sized ? 1 : 0)
        caretHookInstalled = addedDelegate || addedSetter
        return caretHookInstalled
    }

    /// Sends the keyboard view's caret to Godot when only the caret moved.
    @MainActor
    private static func reportCaret(_ view: UITextView, fromFloat: Bool = false) {
        // During a space-bar drag only our own floating-cursor moves count:
        // UIKit keeps setting the hidden view's selection back to the end.
        if floatActive && !fromFloat {
            return
        }
        // If the text changed, Godot's own observeTextChange: is handling it.
        let text = view.text ?? ""
        guard text == (view.value(forKey: "previousText") as? String ?? "") else {
            return
        }
        let range = view.selectedRange
        let ns = text as NSString
        guard range.location != NSNotFound, NSMaxRange(range) <= ns.length else {
            return
        }
        // Both hooks can fire for one move; only send real changes.
        if let prev = (view.value(forKey: "previousSelectedRange") as? NSValue)?.rangeValue,
           NSEqualRanges(prev, range) {
            return
        }
        let column = ns.substring(to: range.location).unicodeScalars.count
        let length = ns.substring(with: range).unicodeScalars.count
        // Keep Godot's typing diff in step with where the caret now is.
        view.setValue(NSValue(range: range), forKey: "previousSelectedRange")
        NSLog("BBNative caret: moved to %d (+%d)", column, length)
        BudgetBankNative.caretTarget?.keyboard_caret_moved.emit(column, length)
    }

    /// Godot creates the keyboard view with `[GDTKeyboardInputView new]`
    /// (0x0 frame, hidden) and never sizes it. The space-bar trackpad moves a
    /// floating cursor in points and asks the view which character is under
    /// it; with no width that answer never changes, so the caret never moves.
    /// A wide frame gives the text a real layout (one line per line of text,
    /// no wrapping). The view stays hidden, so nothing shows on screen.
    @MainActor
    private static func giveKeyboardViewALayout(_ tv: UITextView) -> Bool {
        tv.frame = CGRect(x: 0, y: 0, width: 10_000, height: 2_000)
        // Same size as a native iOS text field, so a drag moves the caret
        // about as far per character as it would in a normal app.
        tv.font = UIFont.systemFont(ofSize: 17)
        tv.textContainerInset = .zero
        tv.isScrollEnabled = false
        return tv.bounds.width > 0
    }

    /// Overrides UITextView's floating-cursor methods on Godot's keyboard view:
    /// each calls UITextView's own version, then logs what happened. The
    /// update also moves the caret under the trackpad point itself, because
    /// UIKit doesn't for this hidden view (seen on the iPhone 2026-10-09).
    /// Remove the logging once the caret works.
    @MainActor
    private static func addFloatingCursorLogging(to cls: AnyClass) -> Bool {
        typealias PointFn = @convention(c) (AnyObject, Selector, CGPoint) -> Void
        typealias VoidFn = @convention(c) (AnyObject, Selector) -> Void
        var added = 0

        let beginSel = NSSelectorFromString("beginFloatingCursorAtPoint:")
        if let m = class_getInstanceMethod(UITextView.self, beginSel) {
            let callSuper = unsafeBitCast(method_getImplementation(m), to: PointFn.self)
            let block: @convention(block) (UITextView, CGPoint) -> Void = { view, point in
                callSuper(view, beginSel, point)
                BudgetBankNative.lastLoggedOffset = -1
                BudgetBankNative.floatUpdates = 0
                BudgetBankNative.floatMinX = point.x
                BudgetBankNative.floatMaxX = point.x
                BudgetBankNative.floatActive = true
                BudgetBankNative.measureCharacters(view, beginX: point.x)
                NSLog("BBNative float begin at (%.0f, %.0f), view %.0fx%.0f, hidden %d, selection %d+%d",
                      point.x, point.y, view.bounds.width, view.bounds.height,
                      view.isHidden ? 1 : 0, view.selectedRange.location, view.selectedRange.length)
            }
            if class_addMethod(cls, beginSel, imp_implementationWithBlock(block), "v@:{CGPoint=dd}") { added += 1 }
        }

        let updateSel = NSSelectorFromString("updateFloatingCursorAtPoint:")
        if let m = class_getInstanceMethod(UITextView.self, updateSel) {
            let callSuper = unsafeBitCast(method_getImplementation(m), to: PointFn.self)
            let block: @convention(block) (UITextView, CGPoint) -> Void = { view, point in
                callSuper(view, updateSel, point)
                BudgetBankNative.floatUpdates += 1
                BudgetBankNative.floatMinX = min(BudgetBankNative.floatMinX, point.x)
                BudgetBankNative.floatMaxX = max(BudgetBankNative.floatMaxX, point.x)
                // UIKit's closestPosition(to:) answers the end of the text for
                // every point in this hidden view (iPhone 2026-10-19: x 1..481,
                // always 10), so use the character positions measured at begin.
                let offset = BudgetBankNative.offsetNearest(x: point.x)
                // Updates come many times a second: log when the character
                // under the point changes, and every 15th update.
                if offset != BudgetBankNative.lastLoggedOffset || BudgetBankNative.floatUpdates % 15 == 0 {
                    BudgetBankNative.lastLoggedOffset = offset
                    NSLog("BBNative float update #%d at (%.0f, %.0f): char under point %d, selection %d+%d",
                          BudgetBankNative.floatUpdates, point.x, point.y, offset,
                          view.selectedRange.location, view.selectedRange.length)
                }
                // Fallback: UIKit doesn't move the caret of Godot's hidden
                // keyboard view during the drag, so put it under the point
                // ourselves (UTF-16 offsets, like selectedRange). reportCaret
                // sends it to Godot and skips it if nothing changed.
                let length = (view.text ?? "").utf16.count
                if offset >= 0 && offset <= length {
                    let wanted = NSRange(location: offset, length: 0)
                    BudgetBankNative.floatWanted = wanted
                    if !NSEqualRanges(view.selectedRange, wanted) {
                        view.selectedRange = wanted
                    }
                    BudgetBankNative.reportCaret(view, fromFloat: true)
                }
            }
            if class_addMethod(cls, updateSel, imp_implementationWithBlock(block), "v@:{CGPoint=dd}") { added += 1 }
        }

        let endSel = NSSelectorFromString("endFloatingCursor")
        if let m = class_getInstanceMethod(UITextView.self, endSel) {
            let callSuper = unsafeBitCast(method_getImplementation(m), to: VoidFn.self)
            let block: @convention(block) (UITextView) -> Void = { view in
                callSuper(view, endSel)
                // UIKit may put its own (end-of-text) selection back here.
                if let wanted = BudgetBankNative.floatWanted,
                   NSMaxRange(wanted) <= (view.text ?? "").utf16.count,
                   !NSEqualRanges(view.selectedRange, wanted) {
                    view.selectedRange = wanted
                }
                NSLog("BBNative float end, selection %d+%d, %d updates, x %.0f..%.0f",
                      view.selectedRange.location, view.selectedRange.length,
                      BudgetBankNative.floatUpdates, BudgetBankNative.floatMinX, BudgetBankNative.floatMaxX)
                BudgetBankNative.reportCaret(view, fromFloat: true)
                BudgetBankNative.floatActive = false
                BudgetBankNative.floatWanted = nil
            }
            if class_addMethod(cls, endSel, imp_implementationWithBlock(block), "v@:") { added += 1 }
        }
        NSLog("BBNative caret: floating cursor methods hooked %d/3", added)
        return added == 3
    }

    nonisolated(unsafe) private static var floatActive = false
    nonisolated(unsafe) private static var floatWanted: NSRange? = nil
    /// (UTF-16 offset, x in the view) for every caret spot, measured at begin.
    nonisolated(unsafe) private static var caretSpots: [(offset: Int, x: CGFloat)] = []

    /// Measures where the caret sits before each character with the view's
    /// font. The floating cursor's begin point is at the current caret, so
    /// that pins the measured positions to the view's coordinates (any text
    /// inset or line padding drops out).
    @MainActor
    private static func measureCharacters(_ view: UITextView, beginX: CGFloat) {
        let ns = (view.text ?? "") as NSString
        let font = view.font ?? UIFont.systemFont(ofSize: 17)
        let attrs: [NSAttributedString.Key: Any] = [.font: font]
        var spots: [(offset: Int, x: CGFloat)] = [(offset: 0, x: 0)]
        var i = 0
        while i < ns.length {
            i = NSMaxRange(ns.rangeOfComposedCharacterSequence(at: i))
            let width = (ns.substring(to: i) as NSString).size(withAttributes: attrs).width
            spots.append((offset: i, x: width))
        }
        let caret = min(max(view.selectedRange.location, 0), ns.length)
        let caretX = spots.first(where: { $0.offset >= caret })?.x ?? (spots.last?.x ?? 0)
        let shift = beginX - caretX
        caretSpots = spots.map { (offset: $0.offset, x: $0.x + shift) }
        NSLog("BBNative float measured %d spots, text width %.0f, shift %.0f",
              caretSpots.count, spots.last?.x ?? 0, shift)
    }

    /// The caret spot closest to `x` (UTF-16 offset), or -2 if nothing was measured.
    private static func offsetNearest(x: CGFloat) -> Int {
        var best = -2
        var bestDist = CGFloat.greatestFiniteMagnitude
        for spot in caretSpots {
            let d = abs(spot.x - x)
            if d < bestDist {
                bestDist = d
                best = spot.offset
            }
        }
        return best
    }

    nonisolated(unsafe) private static var lastLoggedOffset = -1
    nonisolated(unsafe) private static var floatUpdates = 0
    nonisolated(unsafe) private static var floatMinX: CGFloat = 0
    nonisolated(unsafe) private static var floatMaxX: CGFloat = 0

    @MainActor
    private static func findView(of cls: AnyClass, in view: UIView) -> UITextView? {
        if view.isKind(of: cls) {
            return view as? UITextView
        }
        for sub in view.subviews {
            if let found = findView(of: cls, in: sub) {
                return found
            }
        }
        return nil
    }
#endif
}

#if os(iOS) && canImport(LinkKit)
/// Plaid Link's window: as large as the screen (so it turns with it), but only
/// `area` of it is there; every tap beside it goes to the game underneath.
@MainActor
private final class PlaidLinkWindow: UIWindow {
    /// Shares of the screen, 0-1.
    var area = CGRect(x: 0, y: 0, width: 1, height: 1) {
        didSet { rootViewController?.view.setNeedsLayout() }
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        return hit === self || hit === rootViewController?.view ? nil : hit
    }
}

/// Holds Plaid Link's view controller in the window's `area`.
/// - A tap that doesn't land on a field, button or link closes the keyboard,
///   and dragging Link's page closes it too.
@MainActor
private final class PlaidLinkHost: UIViewController, UIGestureRecognizerDelegate {
    private let content: UIViewController
    private weak var game: UIViewController?

    init(content: UIViewController, turnsLike game: UIViewController?) {
        self.content = content
        self.game = game
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        game?.supportedInterfaceOrientations ?? .landscape
    }
    override var prefersStatusBarHidden: Bool { game?.prefersStatusBarHidden ?? true }
    override var prefersHomeIndicatorAutoHidden: Bool { game?.prefersHomeIndicatorAutoHidden ?? false }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard let area = (view.window as? PlaidLinkWindow)?.area else { return }
        let all = view.bounds
        content.view.frame = CGRect(
            x: all.width * area.minX, y: all.height * area.minY,
            width: all.width * area.width, height: all.height * area.height).integral
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        addChild(content)
        content.view.clipsToBounds = true
        view.addSubview(content.view)
        content.didMove(toParent: self)

        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
        tap.cancelsTouchesInView = false   // the tap still reaches Link
        tap.delegate = self
        view.addGestureRecognizer(tap)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        for web in Self.webViews(in: view) {
            web.scrollView.keyboardDismissMode = .onDrag
        }
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        true
    }

    @objc private func tapped(_ recognizer: UITapGestureRecognizer) {
        let point = recognizer.location(in: view)
        let hit = view.hitTest(point, with: nil)
        // Native controls: leave them alone.
        if hit is UITextField || hit is UITextView || hit is UIControl {
            return
        }
        guard let web = Self.webViews(in: view).first(where: { hit?.isDescendant(of: $0) ?? false }) else {
            view.endEditing(true)
            return
        }
        // Inside Link's web page: ask the page whether the tap hit something
        // interactive; if not, blur the focused field and close the keyboard.
        let p = recognizer.location(in: web)
        let js = """
        (function(){var e=document.elementFromPoint(\(p.x),\(p.y));
        while(e){var t=e.tagName;
        if(t==='INPUT'||t==='TEXTAREA'||t==='SELECT'||t==='BUTTON'||t==='A'||t==='LABEL'||t==='IFRAME'||e.isContentEditable||e.getAttribute('role')==='button'||e.getAttribute('role')==='option'){return true;}
        e=e.parentElement;}
        if(document.activeElement){document.activeElement.blur();}
        return false;})()
        """
        web.evaluateJavaScript(js) { [weak self] result, _ in
            if (result as? Bool) != true {
                self?.view.endEditing(true)
            }
        }
    }

    private static func webViews(in root: UIView) -> [WKWebView] {
        var found: [WKWebView] = []
        var stack: [UIView] = [root]
        while let v = stack.popLast() {
            if let web = v as? WKWebView {
                found.append(web)
            } else {
                stack.append(contentsOf: v.subviews)
            }
        }
        return found
    }
}
#endif
