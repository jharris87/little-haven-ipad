import SwiftUI
import UIKit

enum TouchPhase {
    case began, moved, ended
}

/// One touch event. `id` is stable for the lifetime of a finger on the glass.
struct TouchEvent {
    let phase: TouchPhase
    let id: Int
    let point: CGPoint
    let time: TimeInterval
}

/// A transparent UIView that reports every finger separately (SwiftUI gestures are single-touch).
final class TouchCaptureView: UIView {
    var handler: ((TouchEvent) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = true
        backgroundColor = .clear
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    private func send(_ touches: Set<UITouch>, _ phase: TouchPhase, _ event: UIEvent?) {
        guard let handler else { return }
        for t in touches {
            let id = ObjectIdentifier(t).hashValue
            if phase == .moved, let coalesced = event?.coalescedTouches(for: t), coalesced.count > 1 {
                for c in coalesced {
                    handler(TouchEvent(phase: .moved, id: id, point: c.location(in: self), time: c.timestamp))
                }
            } else {
                handler(TouchEvent(phase: phase, id: id, point: t.location(in: self), time: t.timestamp))
            }
        }
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) { send(touches, .began, event) }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) { send(touches, .moved, event) }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { send(touches, .ended, event) }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { send(touches, .ended, event) }
}

struct MultiTouchLayer: UIViewRepresentable {
    var handler: (TouchEvent) -> Void

    func makeUIView(context: Context) -> TouchCaptureView {
        let v = TouchCaptureView(frame: .zero)
        v.handler = handler
        return v
    }

    func updateUIView(_ uiView: TouchCaptureView, context: Context) {
        uiView.handler = handler
    }
}
