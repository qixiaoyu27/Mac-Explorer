import AppKit
import QuartzCore

/// Centralized Apple Fluid Spring (ProMotion Snappy) motion engine for Mac Explorer.
/// Physics baseline: stiffness = 700, damping = 42.5, mass = 1.0 (zeta ≈ 0.80, t95 ≈ 105ms).
/// All spatial motion is strictly GPU-composited via CALayer transforms/positions without
/// mutating anchorPoint or AppKit frame/layout invariants, degrades under macOS Reduce Motion,
/// and can be completely disabled (including fades) independently via the in-app preference.
enum ExplorerMotion {
  static let preferenceKey = "animationsEnabled"
  static var animationsEnabled = true

  static func isEnabled(in defaults: UserDefaults) -> Bool {
    defaults.object(forKey: preferenceKey) as? Bool ?? true
  }

  static func configure(_ defaults: UserDefaults) {
    animationsEnabled = isEnabled(in: defaults)
  }

  static func setEnabled(_ enabled: Bool, in defaults: UserDefaults) {
    defaults.set(enabled, forKey: preferenceKey)
    animationsEnabled = enabled
  }

  enum Spring {
    /// Primary ProMotion Snappy spring: high initial punch, ~1.5% micro-settle, zero sluggish tail.
    static let snappy = (stiffness: CGFloat(700), damping: CGFloat(42.5), mass: CGFloat(1.0))
    /// Tighter spring for tactile button release, hover pill glide, and micro-nudges.
    static let crisp = (stiffness: CGFloat(840), damping: CGFloat(48.0), mass: CGFloat(1.0))
    /// Slightly gentler spring for wider travel (right pane reveal, modal dialogs).
    static let sheet = (stiffness: CGFloat(660), damping: CGFloat(41.5), mass: CGFloat(1.0))
  }

  static let fastDuration: CFTimeInterval = 0.068
  static let opacityRevealDuration: CFTimeInterval = 0.075
  static let pressScale: CGFloat = 0.955

  static var reduceMotion: Bool {
    NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
  }

  /// Whether brief opacity fades are permitted (disabled completely when the in-app toggle is off).
  static var allowsFade: Bool {
    animationsEnabled
  }

  static var isEnabled: Bool {
    animationsEnabled && !reduceMotion
  }

  static var smoothOutCurve: CAMediaTimingFunction {
    CAMediaTimingFunction(controlPoints: 0.16, 1.0, 0.3, 1.0)
  }

  /// Ensures a view is layer-backed before running Core Animation transitions.
  @discardableResult
  static func ensureLayer(_ view: NSView) -> CALayer? {
    if !view.wantsLayer { view.wantsLayer = true }
    return view.layer
  }

  /// Creates a real CASpringAnimation tuned to our ProMotion Snappy baseline.
  static func springAnimation(
    keyPath: String,
    from: Any?,
    to: Any?,
    stiffness: CGFloat = Spring.snappy.stiffness,
    damping: CGFloat = Spring.snappy.damping,
    mass: CGFloat = Spring.snappy.mass,
    initialVelocity: CGFloat = 0,
    maxDuration: CFTimeInterval = 0.24
  ) -> CASpringAnimation {
    let anim = CASpringAnimation(keyPath: keyPath)
    anim.fromValue = from
    anim.toValue = to
    anim.mass = mass
    anim.stiffness = stiffness
    anim.damping = damping
    anim.initialVelocity = initialVelocity
    anim.duration = min(maxDuration, anim.settlingDuration)
    return anim
  }

  /// Builds a CATransform3D that scales around `center` and translates by `offset`
  /// without ever changing `layer.anchorPoint` (preserving AppKit frame & scroll geometry).
  static func centeredTransform(center: CGPoint, scale: CGFloat = 1, offset: CGPoint = .zero) -> CATransform3D {
    var t = CATransform3DIdentity
    if offset.x != 0 || offset.y != 0 {
      t = CATransform3DTranslate(t, offset.x, offset.y, 0)
    }
    if abs(scale - 1) > 0.0001 {
      t = CATransform3DTranslate(t, center.x, center.y, 0)
      t = CATransform3DScale(t, scale, scale, 1)
      t = CATransform3DTranslate(t, -center.x, -center.y, 0)
    }
    return t
  }

  /// Runs a crisp Apple Fluid Spring entrance (centered scale + offset + rapid opacity ramp).
  /// Under macOS Reduce Motion, performs only a gentle, brief opacity fade without spatial movement.
  /// When the in-app animation setting is off, skips both transitions and opacity fades completely.
  static func animateEntrance(
    of view: NSView,
    anchorCenter: CGPoint? = nil,
    fromScale: CGFloat = 0.978,
    fromOffset: CGPoint = CGPoint(x: 0, y: 4),
    fromOpacity: Float = 0.2,
    stiffness: CGFloat = Spring.snappy.stiffness,
    damping: CGFloat = Spring.snappy.damping,
    maxDuration: CFTimeInterval = 0.21,
    key: String = "explorer.entrance"
  ) {
    guard allowsFade else {
      if let layer = view.layer {
        layer.removeAnimation(forKey: key)
        layer.removeAnimation(forKey: "\(key).opacity")
      }
      return
    }
    guard view.window != nil, view.bounds.width > 0, view.bounds.height > 0,
          let layer = ensureLayer(view) else { return }

    layer.removeAnimation(forKey: key)
    layer.removeAnimation(forKey: "\(key).opacity")

    if reduceMotion {
      let fade = CABasicAnimation(keyPath: "opacity")
      fade.fromValue = max(0.55, fromOpacity)
      fade.toValue = Float(1)
      fade.duration = 0.085
      fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
      layer.add(fade, forKey: "\(key).opacity")
      return
    }

    let center = anchorCenter ?? CGPoint(x: layer.bounds.midX, y: layer.bounds.midY)
    let startTransform = centeredTransform(center: center, scale: fromScale, offset: fromOffset)
    let spring = springAnimation(
      keyPath: "transform",
      from: NSValue(caTransform3D: startTransform),
      to: NSValue(caTransform3D: CATransform3DIdentity),
      stiffness: stiffness,
      damping: damping,
      maxDuration: maxDuration
    )
    layer.add(spring, forKey: key)

    if fromOpacity < 0.99 {
      let fade = CABasicAnimation(keyPath: "opacity")
      fade.fromValue = fromOpacity
      fade.toValue = Float(1)
      fade.duration = opacityRevealDuration
      fade.timingFunction = smoothOutCurve
      layer.add(fade, forKey: "\(key).opacity")
    }
  }

  /// Runs a brief opacity fade-in from `fromOpacity` to `1` on `view` unless app animations are off.
  static func animateOpacityReveal(
    of view: NSView,
    from fromOpacity: Float = 0,
    duration: CFTimeInterval,
    reducedDuration: CFTimeInterval,
    key: String
  ) {
    guard allowsFade else {
      view.layer?.removeAnimation(forKey: key)
      return
    }
    guard let layer = ensureLayer(view) else { return }
    layer.removeAnimation(forKey: key)
    let fade = CABasicAnimation(keyPath: "opacity")
    fade.fromValue = fromOpacity
    fade.toValue = Float(1)
    fade.duration = reduceMotion ? reducedDuration : duration
    fade.timingFunction = smoothOutCurve
    layer.add(fade, forKey: key)
  }

  /// Translates a layer smoothly from a prior FLIP delta `(dx, dy)` back to `(0, 0)` with spring physics.
  static func animateFLIP(
    view: NSView,
    dx: CGFloat,
    dy: CGFloat,
    delay: CFTimeInterval = 0,
    stiffness: CGFloat = Spring.snappy.stiffness,
    damping: CGFloat = Spring.snappy.damping,
    maxDuration: CFTimeInterval = 0.225,
    key: String = "explorer.flip"
  ) {
    guard isEnabled else {
      view.layer?.removeAnimation(forKey: key)
      return
    }
    guard abs(dx) > 0.5 || abs(dy) > 0.5,
          view.window != nil, let layer = ensureLayer(view) else { return }

    // Account for any active in-flight FLIP transform so rapid re-sorts/toggles stay interruptible.
    let current = (layer.presentation() ?? layer).transform
    let start = CATransform3DTranslate(current, dx, dy, 0)
    layer.removeAnimation(forKey: key)

    let spring = springAnimation(
      keyPath: "transform",
      from: NSValue(caTransform3D: start),
      to: NSValue(caTransform3D: CATransform3DIdentity),
      stiffness: stiffness,
      damping: damping,
      maxDuration: maxDuration
    )
    if delay > 0 {
      spring.beginTime = CACurrentMediaTime() + delay
      spring.fillMode = .backwards
    }
    layer.add(spring, forKey: key)
  }

  /// Retargetable spring glide for a CALayer's frame (`position` + `bounds`), reading the live
  /// `presentation()` layer so mid-flight direction changes never jump.
  static func springLayerFrame(
    _ layer: CALayer,
    to frame: CGRect,
    animated: Bool,
    stiffness: CGFloat = Spring.snappy.stiffness,
    damping: CGFloat = Spring.snappy.damping,
    maxDuration: CFTimeInterval = 0.21,
    stretchHeight: CGFloat = 0
  ) {
    let targetPos = CGPoint(x: frame.midX, y: frame.midY)
    let targetBounds = CGRect(origin: .zero, size: frame.size)

    let pres = layer.presentation() ?? layer
    let fromPos = pres.position
    let fromBounds = pres.bounds

    CATransaction.begin()
    CATransaction.setDisableActions(true)
    layer.position = targetPos
    layer.bounds = targetBounds
    layer.removeAnimation(forKey: "explorer.glide.pos")
    layer.removeAnimation(forKey: "explorer.glide.bounds")
    layer.removeAnimation(forKey: "explorer.glide.stretch")

    if animated && isEnabled && (hypot(fromPos.x - targetPos.x, fromPos.y - targetPos.y) > 0.5 || abs(fromBounds.width - targetBounds.width) > 0.5 || abs(fromBounds.height - targetBounds.height) > 0.5) {
      let posAnim = springAnimation(
        keyPath: "position",
        from: NSValue(point: fromPos),
        to: NSValue(point: targetPos),
        stiffness: stiffness,
        damping: damping,
        maxDuration: maxDuration
      )
      layer.add(posAnim, forKey: "explorer.glide.pos")

      if abs(fromBounds.width - targetBounds.width) > 0.5 || abs(fromBounds.height - targetBounds.height) > 0.5 {
        let boundsAnim = springAnimation(
          keyPath: "bounds",
          from: NSValue(rect: fromBounds),
          to: NSValue(rect: targetBounds),
          stiffness: stiffness,
          damping: damping,
          maxDuration: maxDuration
        )
        layer.add(boundsAnim, forKey: "explorer.glide.bounds")
      } else if stretchHeight > 0.5 {
        let stretch = CAKeyframeAnimation(keyPath: "bounds.size.height")
        stretch.values = [targetBounds.height, targetBounds.height + stretchHeight, targetBounds.height]
        stretch.keyTimes = [0, 0.36, 1]
        stretch.duration = min(0.19, maxDuration)
        stretch.timingFunctions = [smoothOutCurve, smoothOutCurve]
        layer.add(stretch, forKey: "explorer.glide.stretch")
      }
    }
    CATransaction.commit()
  }

  /// Tactile press compression and spring release for interactive buttons.
  static func animatePress(of view: NSView, pressed: Bool) {
    guard isEnabled else {
      if let layer = view.layer {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.transform = CATransform3DIdentity
        layer.removeAnimation(forKey: "explorer.press")
        CATransaction.commit()
      }
      return
    }
    guard view.window != nil, view.bounds.width > 0, view.bounds.height > 0,
          let layer = ensureLayer(view) else { return }

    let center = CGPoint(x: layer.bounds.midX, y: layer.bounds.midY)
    let current = (layer.presentation() ?? layer).transform
    let target = pressed ? centeredTransform(center: center, scale: pressScale) : CATransform3DIdentity

    CATransaction.begin()
    CATransaction.setDisableActions(true)
    layer.transform = target
    layer.removeAnimation(forKey: "explorer.press")
    if pressed {
      let anim = CABasicAnimation(keyPath: "transform")
      anim.fromValue = NSValue(caTransform3D: current)
      anim.toValue = NSValue(caTransform3D: target)
      anim.duration = fastDuration
      anim.timingFunction = smoothOutCurve
      layer.add(anim, forKey: "explorer.press")
    } else {
      let anim = springAnimation(
        keyPath: "transform",
        from: NSValue(caTransform3D: current),
        to: NSValue(caTransform3D: target),
        stiffness: Spring.crisp.stiffness,
        damping: Spring.crisp.damping,
        maxDuration: 0.17
      )
      layer.add(anim, forKey: "explorer.press")
    }
    CATransaction.commit()
  }

  /// Smooth color crossfade for a CALayer backgroundColor (interruption-safe).
  static func animateBackgroundColor(_ layer: CALayer, to color: CGColor, animated: Bool, duration: CFTimeInterval = fastDuration) {
    let previous = (layer.presentation() ?? layer).backgroundColor
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    layer.backgroundColor = color
    layer.removeAnimation(forKey: "explorer.bg")
    if animated && isEnabled && previous != color {
      let anim = CABasicAnimation(keyPath: "backgroundColor")
      anim.fromValue = previous
      anim.toValue = color
      anim.duration = duration
      anim.timingFunction = smoothOutCurve
      layer.add(anim, forKey: "explorer.bg")
    }
    CATransaction.commit()
  }

  /// Smooth opacity transition for a CALayer (interruption-safe).
  static func animateOpacity(_ layer: CALayer, to opacity: Float, animated: Bool, duration: CFTimeInterval = 0.085) {
    let previous = (layer.presentation() ?? layer).opacity
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    layer.opacity = opacity
    layer.removeAnimation(forKey: "explorer.opacity")
    if animated && allowsFade && abs(previous - opacity) > 0.001 {
      let anim = CABasicAnimation(keyPath: "opacity")
      anim.fromValue = previous
      anim.toValue = opacity
      anim.duration = reduceMotion ? min(duration, 0.07) : duration
      anim.timingFunction = smoothOutCurve
      layer.add(anim, forKey: "explorer.opacity")
    }
    CATransaction.commit()
  }

  /// Subtle directional nudge for navigation buttons (Back, Forward, Up).
  static func animateNudge(of view: NSView, dx: CGFloat = 0, dy: CGFloat = 0) {
    let key = "explorer.nudge"
    guard isEnabled else {
      view.layer?.removeAnimation(forKey: key)
      return
    }
    guard view.window != nil, let layer = ensureLayer(view) else { return }
    layer.removeAnimation(forKey: key)
    let anim = CAKeyframeAnimation(keyPath: "transform")
    let peak = CATransform3DMakeTranslation(dx, dy, 0)
    anim.values = [
      NSValue(caTransform3D: CATransform3DIdentity),
      NSValue(caTransform3D: peak),
      NSValue(caTransform3D: CATransform3DIdentity)
    ]
    anim.keyTimes = [0, 0.35, 1]
    anim.duration = 0.175
    anim.timingFunctions = [smoothOutCurve, smoothOutCurve]
    layer.add(anim, forKey: key)
  }

  /// Crisp 180-degree spin around view center for Refresh.
  static func animateSpin(of view: NSView) {
    let key = "explorer.spin"
    guard isEnabled else {
      view.layer?.removeAnimation(forKey: key)
      return
    }
    guard view.window != nil, view.bounds.width > 0, view.bounds.height > 0,
          let layer = ensureLayer(view) else { return }
    layer.removeAnimation(forKey: key)
    let cx = layer.bounds.midX
    let cy = layer.bounds.midY
    var start = CATransform3DIdentity
    start = CATransform3DTranslate(start, cx, cy, 0)
    start = CATransform3DRotate(start, -.pi, 0, 0, 1)
    start = CATransform3DTranslate(start, -cx, -cy, 0)
    let anim = springAnimation(
      keyPath: "transform",
      from: NSValue(caTransform3D: start),
      to: NSValue(caTransform3D: CATransform3DIdentity),
      stiffness: 560,
      damping: 38,
      maxDuration: 0.28
    )
    layer.add(anim, forKey: key)
  }
}
