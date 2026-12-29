import Foundation

/// The annotations at one moment, including where each one was.
///
/// Annotations are objects that moving and resizing change in place, so
/// remembering the list alone could not undo either.
struct AnnotationSnapshot {
    private let annotations: [Annotation]
    private let geometry: [() -> Void]

    init(_ annotations: [Annotation]) {
        self.annotations = annotations
        geometry = annotations.map { $0.geometryRestorer() }
    }

    /// Puts every annotation back where it was and returns the list.
    func restore() -> [Annotation] {
        geometry.forEach { $0() }
        return annotations
    }
}

extension Annotation {
    /// A closure that puts this annotation back where it is now.
    fileprivate func geometryRestorer() -> () -> Void {
        let place = placeRestorer()
        let angle = rotation
        return { [self] in
            place()
            rotation = angle
        }
    }

    private func placeRestorer() -> () -> Void {
        switch self {
        case let item as RectResizable:
            let rect = item.rect
            return { item.rect = rect }
        case let item as LineAnnotation:          return keep(item, \.start, \.end)
        case let item as ArrowAnnotation:         return keep(item, \.start, \.end)
        case let item as RulerAnnotation:         return keep(item, \.start, \.end)
        case let item as PenAnnotation:           return keep(item, \.points)
        case let item as FreehandArrowAnnotation: return keep(item, \.points)
        case let item as TextAnnotation:          return keep(item, \.origin)
        case let item as TextOutlineAnnotation:   return keep(item, \.origin)
        case let item as TextBackgroundAnnotation: return keep(item, \.origin)
        case let item as EmojiAnnotation:         return keep(item, \.origin)
        case let item as CursorAnnotation:        return keep(item, \.origin)
        case let item as ImageAnnotation:         return keep(item, \.origin, \.size)
        case let item as StepAnnotation:          return keep(item, \.center)
        default:                                  return {}
        }
    }

    private func keep<Item: AnyObject, Value>(
        _ item: Item, _ path: ReferenceWritableKeyPath<Item, Value>
    ) -> () -> Void {
        let value = item[keyPath: path]
        return { item[keyPath: path] = value }
    }

    private func keep<Item: AnyObject, First, Second>(
        _ item: Item,
        _ first: ReferenceWritableKeyPath<Item, First>,
        _ second: ReferenceWritableKeyPath<Item, Second>
    ) -> () -> Void {
        let restoreFirst = keep(item, first), restoreSecond = keep(item, second)
        return { restoreFirst(); restoreSecond() }
    }
}
