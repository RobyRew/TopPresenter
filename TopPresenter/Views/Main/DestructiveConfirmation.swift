//
//  DestructiveConfirmation.swift
//  TopPresenter
//
//  ONE confirmation contract for every irreversible library deletion.
//
//  Nothing in the app undoes a delete — the undo stack only covers layout boxes —
//  so a mis-click in a context menu permanently destroys a song, a prepared
//  service, a slide or a media entry. That is a real hazard mid-service, when the
//  operator is right-clicking to reorder or find something under time pressure.
//
//  This is the question, once: bind the item that is about to be deleted, and it
//  names it, or says what goes with it, and deletes only on confirm.
//

import SwiftUI

/// Values of the delete-confirmation switch written by builds that ignored it.
enum DeleteConfirmationSetting {
    /// Through 1.0.1-beta.1 the switch was saved and read by nothing: every
    /// delete asked whatever it said, so an operator who had turned it off
    /// saw no difference and left it off. Now that it is read, that forgotten
    /// "off" would make every delete of a song, session, slide or media item
    /// immediate, with nothing saying the behaviour had changed. The stored
    /// values are dropped once, so an updated install starts at the default
    /// (ask); a choice made afterwards is kept.
    static func dropValuesFromBuildsThatIgnoredIt(in defaults: UserDefaults = .standard) {
        let flag = "confirmBeforeDelete_readSince_1_0_1_beta_2"
        guard !defaults.bool(forKey: flag) else { return }
        defaults.removeObject(forKey: "confirmBeforeDelete")
        defaults.removeObject(forKey: "profile_confirmBeforeDelete")
        defaults.set(true, forKey: flag)
    }
}

struct DestructiveConfirmation<Item>: ViewModifier {
    let title: String
    @Binding var item: Item?
    let message: (Item) -> String
    /// Whatever the switch says: more goes than what was clicked.
    let isAlwaysAsked: Bool
    let perform: (Item) -> Void

    /// Settings ▸ Interfață ▸ „Confirmă înainte de ștergere". The toggle was
    /// saved and read by nothing, so every delete asked whatever it said.
    @AppStorage("confirmBeforeDelete") private var isAskedBefore = true
    private var confirms: Bool { isAskedBefore || isAlwaysAsked }

    func body(content: Content) -> some View {
        content
            .onChange(of: item != nil) { _, isSet in
                guard isSet, !confirms, let target = item else { return }
                perform(target)
                item = nil
            }
            .alert(
            title,
            isPresented: Binding(
                get: { confirms && item != nil },
                set: { if !$0 { item = nil } }
            ),
            presenting: item
        ) { target in
            Button(String(localized: "Cancel", comment: "Alert button"), role: .cancel) {
                item = nil
            }
            Button(String(localized: "Delete", comment: "Alert button"), role: .destructive) {
                perform(target)
                item = nil
            }
        } message: { target in
            Text(message(target))
        }
    }
}

extension View {
    /// Gates a destructive action behind a naming confirmation.
    /// - Parameters:
    ///   - title: alert title, e.g. "Delete Song".
    ///   - item: set to the doomed item to raise the alert; cleared on dismiss.
    ///   - name: how to label the item in the message.
    ///   - perform: the actual deletion, run only when the user confirms.
    func confirmDestructive<Item>(
        _ title: String,
        item: Binding<Item?>,
        name: @escaping (Item) -> String,
        perform: @escaping (Item) -> Void
    ) -> some View {
        confirmDestructive(title, item: item, message: {
            String(localized: "Are you sure you want to delete \"\(name($0))\"? This cannot be undone.", comment: "Alert message")
        }, perform: perform)
    }

    /// The same where a sentence of its own says what goes with the item.
    func confirmDestructive<Item>(
        _ title: String,
        item: Binding<Item?>,
        isAlwaysAsked: Bool = false,
        message: @escaping (Item) -> String,
        perform: @escaping (Item) -> Void
    ) -> some View {
        modifier(DestructiveConfirmation(title: title, item: item, message: message, isAlwaysAsked: isAlwaysAsked, perform: perform))
    }
}
