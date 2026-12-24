//
//  DeferredRow.swift
//  TopPresenter
//

import SwiftUI

/// A row built when it is SHOWN, not when the list works out its rows.
///
/// A `List` asks its `ForEach` for every element's identity on each change,
/// and to answer it runs the row closure for every element. Two things made
/// that cost minutes at 27 000 songs: an explicit `.id(…)` on the row (the
/// identity then lives in the row's VALUE, so every row was built), and a row
/// closure that reads observable state (each element then registers an
/// observer). Measured on 27 702 songs: selecting one took 142 s, switching
/// module 130 s. The closure handed to `ForEach` now only wraps the row; the
/// row itself is built here, for the rows on screen.
struct DeferredRow<Content: View>: View {
    @ViewBuilder let content: () -> Content
    var body: some View { content() }
}
