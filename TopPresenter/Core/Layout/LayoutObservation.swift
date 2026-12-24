//
//  LayoutObservation.swift
//  TopPresenter
//
//  What a view that reads a layout is told of.
//

import Observation

/// Observation follows the properties of objects and knows nothing of the
/// entries of a dictionary. The layouts are values in one dictionary, so while
/// that was observed itself, a box moved by one point drew every view again
/// that had read anything of any layout.
///
/// The layouts stay values: a stored undo step cannot change with the current
/// one. Each presenter has one of these beside its layout, and each box one of
/// its own. Nobody reads the numbers, only that they changed.
@Observable
final class LayoutObservation {
    /// Anything at all.
    fileprivate(set) var whole: UInt32 = 0
    /// Which boxes there are, and their order.
    fileprivate(set) var structure: UInt32 = 0
    /// Options, transitions and the text settings of its own: what the boxes
    /// take over.
    fileprivate(set) var chrome: UInt32 = 0
    /// The background. No box asks for it: its sliders styled every text again.
    fileprivate(set) var background: UInt32 = 0

    @Observable
    final class Box {
        fileprivate(set) var tick: UInt32 = 0
    }

    /// Those of deleted boxes stay: taking them out would be a change made
    /// while a view reads.
    @ObservationIgnored private var boxes: [String: Box] = [:]

    func box(_ token: String) -> Box {
        if let known = boxes[token] { return known }
        let new = Box()
        boxes[token] = new
        return new
    }

    // MARK: Changes

    func boxChanged(_ token: String) {
        box(token).tick &+= 1
        whole &+= 1
    }

    func chromeChanged() {
        chrome &+= 1
        whole &+= 1
    }

    func backgroundChanged() {
        background &+= 1
        whole &+= 1
    }

    /// Right whatever it was that changed.
    func allChanged() {
        whole &+= 1
        structure &+= 1
        chrome &+= 1
        background &+= 1
        for box in boxes.values { box.tick &+= 1 }
    }
}
