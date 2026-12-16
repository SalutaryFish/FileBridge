import SwiftUI
import UIKit

/// One sideways pan for the whole window.
///
/// Once it starts, the touch is taken away from whatever is underneath, so swiping across a button
/// never presses it. Up and down movement is left alone and scrolls as usual.
struct SidewaysPan: UIViewRepresentable {
    /// Where the finger went down and which way it is moving. Return false to leave the touch alone.
    var begin: (_ start: CGPoint, _ velocity: CGPoint) -> Bool
    var move: (_ x: CGFloat) -> Void
    var end: (_ x: CGFloat, _ velocity: CGFloat) -> Void

    func makeUIView(context: Context) -> PanView { PanView() }
    func updateUIView(_ v: PanView, context: Context) { (v.begin, v.move, v.end) = (begin, move, end) }

    final class PanView: UIView, UIGestureRecognizerDelegate {
        var begin: (CGPoint, CGPoint) -> Bool = { _, _ in false }
        var move: (CGFloat) -> Void = { _ in }
        var end: (CGFloat, CGFloat) -> Void = { _, _ in }
        private lazy var pan: UIPanGestureRecognizer = {
            let p = UIPanGestureRecognizer(target: self, action: #selector(panned))
            p.maximumNumberOfTouches = 1
            p.delegate = self
            return p
        }()

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
        }
        required init?(coder: NSCoder) { fatalError("not used") }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            pan.view?.removeGestureRecognizer(pan)
            window?.addGestureRecognizer(pan)
        }

        @objc private func panned() {
            let x = pan.translation(in: window).x
            switch pan.state {
            case .began: window?.endEditing(true); move(x)
            case .changed: move(x)
            case .ended: end(x, pan.velocity(in: window).x)
            case .cancelled, .failed: end(0, 0)
            default: break
            }
        }

        override func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
            // Share sheets and the folder picker handle their own touches.
            guard window?.rootViewController?.presentedViewController == nil else { return false }
            let at = pan.location(in: window), t = pan.translation(in: window), v = pan.velocity(in: window)
            guard abs(v.x) > abs(v.y) * 1.4 else { return false }
            return begin(CGPoint(x: at.x - t.x, y: at.y - t.y), v)
        }
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            if touch.location(in: window).x < 24 { return true }
            // Dragging the cursor, selecting text and sliding a switch are not navigation.
            var v = touch.view
            while let here = v {
                if here is UISwitch || here is UISlider || (here is UITextInput && here.isFirstResponder) { return false }
                v = here.superview
            }
            return true
        }
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            other is UIPanGestureRecognizer && other.view is UIScrollView
        }
    }
}
