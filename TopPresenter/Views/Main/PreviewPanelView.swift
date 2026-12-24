//
//  PreviewPanelView.swift
//  TopPresenter
//
//  Created by Cosmin Calin on 14/03/2026.
//

import SwiftUI

/// The panel of the module this window shows. History and Settings have none.
struct PreviewPanelView: View {
    let module: AppState.SidebarItem

    var body: some View {
        switch module {
        case .bible: BiblePreviewPanel()
        case .songs: SongsPreviewPanel()
        case .media: MediaPreviewPanel()
        case .schedule: SchedulePreviewPanel()
        case .customSlides: CustomSlidesPreviewPanel()
        case .history, .settings: EmptyView()
        }
    }
}
