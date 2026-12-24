//
//  BibleSettings.swift
//  TopPresenter
//
//  How the books and verses are listed.
//

import SwiftUI

struct BibleSettings: View {
    @AppStorage("rememberLastModule") private var rememberLastModule = true
    @AppStorage(BibleApparatus.footnotes) private var showFootnotes = false
    @AppStorage("showBookCategoryColors") private var showsColors = true
    @AppStorage("showBookCategoryLabels") private var showsLabels = true
    @AppStorage("bibleBooksAbbreviated") private var isAbbreviated = false
    @AppStorage("bibleBooksLargeText") private var isLarge = false
    @AppStorage("bibleViewMode") private var booksMode = "list"
    @AppStorage(BibleBookLocalization.NameMode.settingKey) private var bookNameMode = BibleBookLocalization.NameMode.translation.rawValue

    var body: some View {
        Section(String(localized: "General", comment: "Settings section")) {
            Toggle(String(localized: "Reține ultimul modul folosit", comment: "Setting label"), isOn: $rememberLastModule)
            Toggle(String(localized: "Afișează note de subsol", comment: "Setting label"), isOn: $showFootnotes)
        }
        Section(String(localized: "Numele cărților", comment: "Settings section")) {
            Picker(selection: $bookNameMode) {
                Text(String(localized: "Limba traducerii", comment: "Book name language option")).tag(BibleBookLocalization.NameMode.translation.rawValue)
                Text(String(localized: "Limba aplicației", comment: "Book name language option")).tag(BibleBookLocalization.NameMode.app.rawValue)
            } label: {
                Text(String(localized: "Afișează cărțile în", comment: "Setting label"))
                Text(String(localized: "„Limba traducerii” potrivește lista cu textul de lângă ea și cu referința de pe ecran. Alege limba aplicației dacă nu citești limba traducerii. Referința proiectată urmează întotdeauna traducerea.", comment: "Setting hint"))
            }
            Picker(String(localized: "Listă sau grilă", comment: "View mode picker"), selection: $booksMode) {
                Text(String(localized: "Listă", comment: "View mode")).tag("list")
                Text(String(localized: "Grilă", comment: "View mode")).tag("grid")
            }
            // Of the grid: in the list there is room for the whole name.
            if booksMode == "grid" {
                SettingToggle(String(localized: "Nume prescurtate", comment: "Setting label"),
                              hint: String(localized: "Butoanele arată „Gen”, „1Împ” în loc de numele întreg — mai multe cărți pe ecran, mai puțin derulat. Numele complet rămâne în tooltip.", comment: "Setting hint"),
                              isOn: $isAbbreviated)
            }
            // A whole name would not fit at this size.
            if booksMode == "grid", isAbbreviated {
                SettingToggle(String(localized: "Text mai mare", comment: "Setting label"),
                              hint: String(localized: "Prescurtările se scriu mult mai mare, lizibile de la distanță.", comment: "Setting hint"), isOn: $isLarge)
            }
        }
        Section(String(localized: "Categorii Cărți", comment: "Settings section")) {
            Toggle(String(localized: "Colorează cărțile pe categorii", comment: "Setting label"), isOn: $showsColors)
            if showsColors {
                Toggle(String(localized: "Afișează eticheta categoriei", comment: "Setting label"), isOn: $showsLabels)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .leading), count: 2), spacing: 6) {
                    ForEach(BibleBookCategory.allCases, id: \.self) { category in
                        Label { Text(category.localizedName).lineLimit(1) } icon: {
                            RoundedRectangle(cornerRadius: 3).fill(category.color).frame(width: 20, height: 14)
                        }
                        .font(.system(size: 13))
                    }
                }
            }
        }
    }
}
