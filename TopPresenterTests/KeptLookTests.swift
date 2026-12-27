//
//  KeptLookTests.swift
//  TopPresenterTests
//
//  What was made of a look stays with it, and what is on is not deleted.
//

import Foundation
import Testing
@testable import TopPresenter

@Suite("Looks — changes stay with the look")
@MainActor
struct KeptLookTests {
    private let plain = PresentationManager.plainLookID
    private let other = UUID(uuidString: "00000000-0000-4000-8000-00000000A003")!

    private func size(_ pm: PresentationManager, _ key: String = "song") -> Double { Double(pm.look(in: key).text.fontSize) }

    @Test func aLookOfTheAppComesBackAsItWasLeft() {
        let store = makeTestDefaults(), pm = makeTestManager(store)
        #expect(pm.applyTheme(id: plain))
        let before = size(pm)
        pm.setText(for: "song") { $0.fontSize = 43 }
        #expect(pm.applyTheme(id: other))
        #expect(size(pm) != 43)
        #expect(pm.isChanged(plain))
        #expect(pm.applyTheme(id: plain))
        #expect(size(pm) == 43, "with another look put on, what was changed was gone")
        #expect(pm.savedTheme(plain)?.payload.text.fontSize == before, "the one of the app is still there to go back to")
        // Also at the next start.
        pm.keepChanges()
        #expect(PresentationManager.storedChangedLooks(in: store)[plain] != nil)

        pm.undoChanges(of: plain)
        #expect(size(pm) == before)
        #expect(!pm.isChanged(plain))
        #expect(PresentationManager.storedChangedLooks(in: store).isEmpty)
    }

    @Test func whatNobodyChangedIsNoChange() {
        let pm = makeTestManager()
        for look in PresentationManager.builtInLooks {
            #expect(pm.applyTheme(id: look.id))
            pm.keepChanges()
            #expect(!pm.isChanged(look.id), "\(look.name)")
        }
        let own = pm.saveCurrentAsTheme(named: "A mea")
        pm.applyTheme(id: plain)
        #expect(!pm.isChanged(own.id))
        #expect(pm.themes.count == 1, "a look that has a name is not kept twice")
    }

    /// Changed before looks were ever used, and gone with the first one.
    @Test func aLookWithoutANameGetsOne() {
        let pm = makeTestManager()
        pm.applyTheme(id: other)
        #expect(pm.themes.isEmpty, "nobody had changed anything")

        let second = makeTestManager()
        second.setText(for: "song") { $0.fontSize = 37 }
        second.applyTheme(id: other)
        #expect(second.themes.count == 1)
        second.applyTheme(id: second.themes[0].id)
        #expect(size(second) == 37)
    }

    @Test func theFirstStartWearsThePlainLook() {
        let store = makeTestDefaults()
        #expect(PresentationManager.isNew(store))
        let pm = makeTestManager(store)
        pm.wearFirstLook()
        #expect(pm.activeThemeID == plain)
        #expect(!pm.isChanged(plain))
        #expect(pm.profile("song").styles[TextBoxSection.verseContent.rawValue]?.fontSize == 100)
        pm.storeLookNow()
        #expect(!PresentationManager.isNew(store), "somebody who has a look keeps it")
    }

    /// The common one, or that of a single screen, went without a word.
    @Test func whatIsOnSomewhereIsNamed() throws {
        let pm = makeTestManager(displays: TestDisplays("laptop", "projector"))
        let own = pm.saveCurrentAsTheme(named: "A mea")
        #expect(pm.wearers(of: own.id).count == 1)
        pm.applyTheme(id: plain)
        #expect(pm.wearers(of: own.id).isEmpty)
        let screen = pm.screens.add(.foyer)
        pm.screens.setLook(own.id, for: "song", on: screen.id)
        #expect(pm.wearers(of: own.id) == [screen.name])
        pm.setUsesPerPresenterThemes(true)
        pm.applyTheme(id: own.id, toProfileOnly: "bible")
        #expect(pm.wearers(of: own.id) == [PresentationManager.contentKeyLabel("bible"), screen.name])
    }

    /// ⌘Z brought back what was on, and not what had been made of the others.
    @Test func undoKnowsTheChangesOfTheOthers() async throws {
        let pm = makeTestManager()
        pm.applyTheme(id: plain)
        pm.setText(for: "song") { $0.fontSize = 43 }
        pm.applyTheme(id: other)
        #expect(pm.isChanged(plain))
        try await Task.sleep(for: .milliseconds(850))
        pm.undoChanges(of: plain)
        #expect(!pm.isChanged(plain))
        pm.undoLayout()
        #expect(pm.isChanged(plain) && pm.theme(plain)?.payload.standalone("song")?.text?.fontSize == 43)
        #expect(pm.activeThemeID == other)
        pm.redoLayout()
        #expect(!pm.isChanged(plain))
    }

    /// Those without a look of their own got one, and followed the common text no more.
    @Test func backToHowItWasSavedLeavesTheOthersFollowing() {
        let pm = makeTestManager()
        pm.applyTheme(id: plain)
        pm.setUsesPerPresenterThemes(true)
        pm.applyTheme(id: other, toProfileOnly: "bible")
        pm.background.opacity = 0.4
        pm.keepChanges()
        #expect(pm.isChanged(plain) && !pm.isChanged(other))
        pm.undoChanges(of: plain)
        pm.keepChanges()
        #expect(!pm.isChanged(plain), "the item stayed in the menu however often it was chosen")
        #expect(pm.profile("song").text == nil && !pm.profile("song").background.enabled)
        #expect(!pm.hasOwnLook("song") && pm.hasOwnLook("bible"))
        #expect(pm.resolvedThemeID(for: "bible") == other)
    }

    /// A look for the songs says nothing of the Bible: what was made of that one
    /// meanwhile was in neither.
    @Test func whatALookSaysNothingOfIsKeptToo() {
        let pm = makeTestManager()
        pm.applyTheme(id: other)
        let songs = pm.saveCurrentAsTheme(named: "Cântări", onlyProfile: "song")
        #expect(pm.activeThemeID == songs.id)
        pm.applyTheme(id: plain)
        #expect(pm.themes.count == 1, "nobody had changed the others")
        pm.applyTheme(id: songs.id)
        pm.setText(for: "bible") { $0.fontSize = 51 }
        pm.applyTheme(id: other)
        let kept = pm.themes.first { $0.id != songs.id }
        #expect(kept?.formatRaw == "bible" && kept?.payload.standalone("bible")?.text?.fontSize == 51)
        #expect(pm.themes.count == 2)
    }

    /// The songs follow the text of a look for the Bible where theirs is the same:
    /// another size of that made looks out of them.
    @Test func whatOnlyFollowsIsNobodysLook() {
        let pm = makeTestManager(), night = UUID(uuidString: "00000000-0000-4000-8000-00000000A001")!
        pm.applyTheme(id: night)
        let bible = pm.saveCurrentAsTheme(named: "Biblia", onlyProfile: "bible")
        pm.keepChanges()
        #expect(!pm.isChanged(bible.id), "it has just been saved")
        pm.applyTheme(id: night)
        pm.applyTheme(id: bible.id)
        let before = size(pm)
        pm.setText(for: "bible") { $0.fontSize += 11 }
        #expect(size(pm) == before + 11, "the test needs a song that follows")
        pm.keepChanges()
        pm.undoChanges(of: bible.id)
        #expect(size(pm) == before && pm.profile("song").text == nil, "it kept the changed size as its own")
        pm.setText(for: "bible") { $0.fontSize += 11 }
        pm.applyTheme(id: other)
        #expect(pm.themes.map(\.name) == ["Biblia"])
        #expect(pm.isChanged(bible.id))
        // And what is made of the songs meanwhile is kept.
        pm.applyTheme(id: bible.id)
        pm.setText(for: "song") { $0.fontSize = 57 }
        pm.applyTheme(id: other)
        #expect(pm.themes.count == 2 && pm.themes.last?.payload.standalone("song")?.text?.fontSize == 57)
        pm.themes.removeLast()
        // One that was deleted is not kept under another name either.
        let whole = pm.saveCurrentAsTheme(named: "Toate")
        pm.setText(for: "song") { $0.fontSize += 5 }
        pm.applyTheme(id: bible.id)
        #expect(pm.deleteTheme(id: whole.id).isEmpty)
        pm.applyTheme(id: other)
        #expect(pm.themes.map(\.name) == ["Biblia"])
    }

    /// A newer file of a look for the Bible, with larger letters.
    @Test func aNewerLookForTheBibleLeavesTheSongs() async throws {
        let pm = makeTestManager(), folder = try libraryFolder("looks"), night = UUID(uuidString: "00000000-0000-4000-8000-00000000A001")!
        pm.applyTheme(id: night)
        let bible = pm.saveCurrentAsTheme(named: "Biblia", onlyProfile: "bible"), file = folder.appending(path: "Biblia.tptheme")
        let second = makeTestManager()
        try await pm.exportTheme(id: bible.id, to: file)
        second.applyTheme(id: night)
        try await second.importTheme(from: file)
        second.applyTheme(id: bible.id)
        let before = size(second)
        pm.setText(for: "bible") { $0.fontSize += 20 }
        pm.background.colorHex = "404040"
        try await pm.exportTheme(id: bible.id, to: file)
        try await second.importTheme(from: file, policy: .replace)
        #expect(size(second, "bible") == before + 20 && size(second) == before)
        #expect(second.look(in: "bible").background.config.colorHex == "404040")
        #expect(second.look(in: "song").background.config.colorHex != "404040")
    }

    /// "Update from the current look", then ⌘Z of an edit made before it.
    @Test func undoDoesNotTakeBackAnUpdate() async throws {
        let pm = makeTestManager()
        let own = pm.saveCurrentAsTheme(named: "A mea")
        pm.setText(for: "song") { $0.fontSize = 41 }
        pm.applyTheme(id: other)
        #expect(pm.isChanged(own.id))
        try await Task.sleep(for: .milliseconds(850))
        pm.registerLayoutUndo()
        pm.background.opacity = 0.3
        pm.updateTheme(id: own.id)
        pm.undoLayout()
        #expect(!pm.isChanged(own.id))
    }

    /// Brought up to date for the songs, it lost what had been made of it for
    /// the Bible.
    @Test func anUpdateIsForOnePresenter() {
        let pm = makeTestManager()
        let own = pm.saveCurrentAsTheme(named: "A mea")
        pm.setUsesPerPresenterThemes(true)
        for key in ["song", "bible"] { pm.applyTheme(id: own.id, toProfileOnly: key) }
        pm.setText(for: "bible") { $0.fontSize = 44 }
        pm.setText(for: "song") { $0.fontSize = 45 }
        pm.applyTheme(id: other, toProfileOnly: "bible")
        pm.updateTheme(id: own.id, for: "song")
        #expect(pm.savedTheme(own.id)?.payload.standalone("song")?.text?.fontSize == 45)
        #expect(pm.isChanged(own.id))
        pm.applyTheme(id: own.id, toProfileOnly: "bible")
        #expect(size(pm, "bible") == 44 && size(pm) == 45)
        pm.updateTheme(id: own.id, for: "bible")
        #expect(!pm.isChanged(own.id))
    }

    @Test func aLookOfTheAppCanBeExported() async throws {
        let pm = makeTestManager(), folder = try libraryFolder("looks")
        try await pm.exportTheme(id: plain, to: folder.appending(path: "1.tptheme"))
        pm.applyTheme(id: plain)
        pm.setText(for: "song") { $0.fontSize = 46 }
        try await pm.exportTheme(id: plain, to: folder.appending(path: "2.tptheme"))
        let second = makeTestManager()
        let read = try await second.importTheme(from: folder.appending(path: "1.tptheme"))
        #expect(read.id != plain)
        try await second.importTheme(from: folder.appending(path: "2.tptheme"))
        #expect(second.themes.map(\.id) == [read.id] && second.themes[0].payload.standalone("song")?.text?.fontSize == 46)
    }

    @Test func aPackageHasWhatTheCardShows() async throws {
        let pm = makeTestManager(), folder = try libraryFolder("looks")
        let own = pm.saveCurrentAsTheme(named: "A mea")
        pm.setText(for: "song") { $0.fontSize = 47 }
        pm.applyTheme(id: other)
        let package = folder.appending(path: "A mea.tptheme")
        try await pm.exportTheme(id: own.id, to: package)
        let second = makeTestManager()
        let read = try await second.importTheme(from: package)
        #expect(read.payload.standalone("song")?.text?.fontSize == 47)

        // Taken in again where it is on in its old state: the new one is on.
        pm.undoChanges(of: own.id)
        pm.applyTheme(id: own.id)
        #expect(size(pm) != 47)
        try await pm.importTheme(from: package, policy: .replace)
        #expect(pm.lastThemeImportOutcome == .replaced)
        #expect(size(pm) == 47, "the old one stayed on, and counted as a change of the new one")
        pm.keepChanges()
        #expect(!pm.isChanged(own.id))
    }

    // MARK: - Boxes

    /// The box for the media was given a file, and another with its id took its
    /// place at the next start.
    @Test func aLiveBoxWithAFileOfItsOwnIsNotReplaced() throws {
        let pm = makeTestManager()
        pm.activeProfileKey = "media"
        var layout = PresentationManager.LayoutProfile.defaultProfile(for: "media")
        #expect(layout.hasLiveMediaBox)
        var box = try #require(layout.mediaBoxes.first { $0.isLive })
        layout.mediaBoxes.append(box)
        let whole = layout.fitted(for: "media")
        #expect(Set(whole.mediaBoxes.map(\.id)).count == whole.mediaBoxes.count)
        #expect(whole.boxOrder.count == Set(whole.boxOrder).count)

        box = try #require(pm.profile("media").mediaBoxes.first { $0.isLive })
        box.sourceRaw = "file"
        pm.updateMediaBox(box)
        let changed = pm.profile("media")
        #expect(changed.liveMediaRemoved)
        #expect(changed.fitted(for: "media").mediaBoxes.count == changed.mediaBoxes.count)
    }

    @Test func aCopiedBoxIsShownForTheOther() throws {
        var layout = PresentationManager.LayoutProfile.defaultProfile(for: "song")
        layout.mediaBoxes.append({ var box = PresentationManager.MediaBox(); box.showOnRaw = "song"; box.displayOnRaw = "chorus"; return box }())
        let copy = layout.copied(to: "bible")
        let box = try #require(copy.mediaBoxes.last)
        #expect(box.showOnRaw == "bible")
        #expect(box.displayOnRaw == "all")
    }
}
