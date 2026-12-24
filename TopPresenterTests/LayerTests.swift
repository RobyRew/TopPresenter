//
//  LayerTests.swift
//  TopPresenterTests
//

import Foundation
import Testing
@testable import TopPresenter

@MainActor
@Suite("Layers")
struct LayerTests {
    @Test func aLayerIsOnForOneScreenAndOffForAnother() {
        let pm = makeTestManager(), stage = pm.screens.add(.stage), clock = pm.layers.add(Layer(.clock)), logo = pm.layers.add(Layer(.text))
        pm.layers.set(clock.id, true, on: stage.id)
        #expect(pm.layers.layers(on: stage.id).map(\.id) == [clock.id])
        #expect(pm.layers.layers(on: Layers.room).isEmpty)
        pm.layers.set(logo.id, true, on: Layers.room)
        pm.layers.set(clock.id, true, on: Layers.room)
        // In the order of the list, not of the switches.
        #expect(pm.layers.layers(on: Layers.room).map(\.id) == [clock.id, logo.id])
        pm.layers.remove(clock.id)
        #expect(pm.layers.layers(on: stage.id).isEmpty)
        #expect(pm.layers.layers(on: Layers.room).map(\.id) == [logo.id])
    }

    @Test func aScreenThatIsRemovedTakesItsSwitchesAlong() {
        let pm = makeTestManager(), stage = pm.screens.add(.stage), clock = pm.layers.add(Layer(.clock))
        pm.layers.set(clock.id, true, on: stage.id)
        pm.screens.remove(stage.id)
        #expect(pm.layers.on.isEmpty)
        #expect(pm.layers.all.count == 1, "the layer itself stays")
    }

    @Test func layersAreThereAgainAfterAStart() {
        let store = makeTestDefaults(), pm = makeTestManager(store)
        let layer = pm.layers.add(Layer(.countdown))
        pm.layers.set(layer.id, true, on: Layers.room)
        let again = makeTestManager(store).layers
        #expect(again.all == pm.layers.all)
        #expect(again.isOn(layer.id, Layers.room))
    }

    /// It has nothing of the look under it: neither its boxes nor its letters.
    @Test func aLayerBringsItsOwnLook() throws {
        let pm = makeTestManager(), layer = Layer(.reference), look = layer.look(pm, key: "bible")
        guard case .text(let box) = layer.content else { Issue.record("a text"); return }
        #expect(look.tokens.contains(layer.token))
        #expect(look.customBox(box.id)?.sourceRaw == "reference")
        #expect(look.text == layer.letters)
        var slide = PresentationManager.SlideValues()
        slide.reference = "Ioan 3:16"
        #expect(box.text(slide) == "Ioan 3:16")
        #expect(box.text(PresentationManager.SlideValues()).isEmpty, "with nothing live there is no reference")
    }

    @Test func aBoxOfALookIsKeptAsALayer() throws {
        let pm = makeTestManager(), box = pm.addCustomTextBox(in: "song")
        pm.activeProfileKey = "song"
        let layer = try #require(pm.layer(from: .custom(box.id)))
        guard case .text(let copy) = layer.content else { Issue.record("a text"); return }
        #expect(copy.text == box.text)
        #expect(copy.frame == box.frame)
        #expect(copy.id != box.id)
        #expect(pm.layer(from: .section(.reference)) == nil)
        #expect(pm.customTextBox(id: box.id, in: "song") != nil, "the look keeps its own")
    }

    @Test func aCountdownRunsToAFullMinute() throws {
        let now = Date(timeIntervalSinceReferenceDate: 1_000_017)
        guard case .text(let box) = Layer(.countdown, now: now).content else { Issue.record("a text"); return }
        let target = try #require(PresentationManager.ClockOptions(raw: box.sourceFormatRaw).target)
        #expect(target.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 60) == 0)
        #expect((600...660).contains(target.timeIntervalSince(now)))
    }
}
