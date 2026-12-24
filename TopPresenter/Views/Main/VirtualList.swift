//
//  VirtualList.swift
//  TopPresenter
//
//  A list for collections the size of the library.
//
//  SwiftUI's `List` is an NSTableView underneath, driven by a coordinator that
//  re-derives the identity of EVERY row on every update — a selection change
//  included — and applies a change of rows by diffing them. Measured in a
//  release build on 42 840 songs: about 70 ms of `ViewListTree.getIDs` per
//  arrow key (0.3–0.5 s of frozen window with everything it sets off), and
//  0.5–2.4 s per typed letter of a search while the list was rebuilt.
//
//  This is the table without that coordinator. It knows how many rows there
//  are, asks for a row's view when the row scrolls into view, and reloads
//  (which builds nothing) when told the rows changed. Row heights are fixed,
//  so a far row is placed exactly and scrolling to it needs no second try.
//

import SwiftUI
import AppKit

struct VirtualList<ID: Hashable>: NSViewRepresentable {
    let count: Int
    /// A new value means the rows changed. The table reloads; it never
    /// compares one set of rows with another.
    let serial: Int
    let id: (Int) -> ID
    /// A header row floats at the top of its group and cannot be selected.
    let isHeader: (Int) -> Bool
    let indexOf: (ID) -> Int?
    var rowHeight: CGFloat = 44
    var headerHeight: CGFloat = 22
    /// nil with `onSelect` nil: rows are not selectable (a grid of buttons).
    var selection: ID?
    var onSelect: ((ID) -> Void)?
    var onDoubleClick: ((ID) -> Void)?
    /// What a row brings with it when it is dragged onto a service.
    var dragged: ((ID) -> [SessionItemDraft])?
    /// A new value scrolls to the top (a new search, sort or filter).
    var topSerial = 0
    /// A new `revealSerial` brings the row `reveal` names to the middle. A
    /// closure, asked only then: finding the row can mean a walk of the
    /// library, and this view is rebuilt on every redraw of its parent.
    var reveal: (() -> ID?)?
    var revealSerial = 0
    /// The view of a row and whether it is the selected one.
    let content: (Int, Bool) -> AnyView

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let table = NSTableView()
        table.headerView = nil
        table.style = .plain
        table.backgroundColor = .clear
        table.usesAutomaticRowHeights = false
        table.rowHeight = rowHeight
        table.intercellSpacing = .zero
        table.gridStyleMask = []
        table.floatsGroupRows = true
        table.allowsMultipleSelection = false
        table.allowsEmptySelection = true
        table.allowsTypeSelect = false
        // The rows draw it themselves, like those of every other list.
        table.selectionHighlightStyle = .none
        table.target = context.coordinator
        table.doubleAction = #selector(Coordinator.doubleClicked)
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("row"))
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        table.dataSource = context.coordinator
        table.delegate = context.coordinator

        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.automaticallyAdjustsContentInsets = false
        context.coordinator.table = table
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        coordinator.environment = context.environment
        guard let table = coordinator.table else { return }

        if coordinator.shownSerial != serial {
            // A table that has just been made (the list after the grid, the
            // grid after the list) opens on the selected row, once it has its
            // size: a turn of the main queue later.
            let isNew = coordinator.shownSerial == nil
            coordinator.shownSerial = serial
            coordinator.reload()
            if isNew, let wanted = reveal?(), let row = indexOf(wanted) {
                DispatchQueue.main.async { coordinator.center(on: row, animated: false) }
            }
        } else {
            coordinator.syncSelection()
            coordinator.refreshVisibleRows()
        }
        if coordinator.shownTop != topSerial {
            coordinator.shownTop = topSerial
            table.scroll(.zero)
        }
        if coordinator.shownReveal != revealSerial {
            coordinator.shownReveal = revealSerial
            if let wanted = reveal?(), let row = indexOf(wanted) { coordinator.center(on: row) }
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate {
        var parent: VirtualList
        var environment = EnvironmentValues()
        weak var table: NSTableView?
        var shownSerial: Int?
        var shownTop: Int
        var shownReveal: Int
        /// The table is being told the selection, not asked for it.
        private var isSettingSelection = false

        init(_ parent: VirtualList) {
            self.parent = parent
            shownTop = parent.topSerial
            shownReveal = parent.revealSerial
        }

        // MARK: Rows

        func numberOfRows(in tableView: NSTableView) -> Int { parent.count }

        func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
            row < parent.count && parent.isHeader(row) ? parent.headerHeight : parent.rowHeight
        }

        func tableView(_ tableView: NSTableView, isGroupRow row: Int) -> Bool {
            row < parent.count && parent.isHeader(row)
        }

        /// What the table may select. A header never; and never NOTHING while
        /// a row is selected: a click under the last row or a ⌘-click on the
        /// selected one emptied the selection with the song still open, and
        /// the next arrow key then opened the first song of the list.
        func tableView(_ tableView: NSTableView,
                       selectionIndexesForProposedSelection proposed: IndexSet) -> IndexSet {
            if isSettingSelection { return proposed }
            guard parent.onSelect != nil else { return IndexSet() }
            let rows = proposed.filteredIndexSet { $0 < parent.count && !parent.isHeader($0) }
            return rows.isEmpty ? tableView.selectedRowIndexes : rows
        }

        // MARK: Dragging, double clicks

        func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> (any NSPasteboardWriting)? {
            guard row < parent.count, !parent.isHeader(row), let drafts = parent.dragged?(parent.id(row)), !drafts.isEmpty else { return nil }
            return DraggedContent.holding(drafts).pasteboardItem
        }

        @objc func doubleClicked() {
            guard let row = table?.clickedRow, row >= 0, row < parent.count, !parent.isHeader(row) else { return }
            parent.onDoubleClick?(parent.id(row))
        }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            guard row < parent.count else { return nil }
            let identifier = NSUserInterfaceItemIdentifier("cell")
            let cell = (tableView.makeView(withIdentifier: identifier, owner: nil) as? HostingCell) ?? {
                let made = HostingCell()
                made.identifier = identifier
                return made
            }()
            cell.show(view(for: row, in: tableView))
            return cell
        }

        /// The row's view, inside the environment of the list it stands in:
        /// a hosting view is a root of its own and inherits none of it.
        private func view(for row: Int, in tableView: NSTableView) -> AnyView {
            let selected = tableView.selectedRow == row
            let content = parent.content
            // Built inside the row's own body (`DeferredRow`), so what the
            // row reads — a hover, a pin — redraws that row by itself.
            return AnyView(
                DeferredRow { content(row, selected) }
                    .environment(\.self, environment)
            )
        }

        func refreshVisibleRows() {
            guard let table else { return }
            let range = table.rows(in: table.visibleRect)
            guard range.length > 0 else { return }
            for row in range.location..<min(range.location + range.length, parent.count) {
                if let cell = table.view(atColumn: 0, row: row, makeIfNecessary: false) as? HostingCell {
                    cell.show(view(for: row, in: table))
                }
            }
        }

        func reload() {
            guard let table else { return }
            isSettingSelection = true
            table.rowHeight = parent.rowHeight
            table.reloadData()
            applySelection(to: table)
            isSettingSelection = false
        }

        // MARK: Selection

        func syncSelection() {
            guard let table else { return }
            isSettingSelection = true
            applySelection(to: table)
            isSettingSelection = false
        }

        /// A reload keeps the selected INDEX, which is another row by then;
        /// the selection is put back by id.
        private func applySelection(to table: NSTableView) {
            let wanted = parent.selection.flatMap(parent.indexOf) ?? -1
            guard wanted != table.selectedRow else { return }
            if wanted >= 0, wanted < parent.count {
                table.selectRowIndexes(IndexSet(integer: wanted), byExtendingSelection: false)
            } else {
                table.deselectAll(nil)
            }
        }

        func tableViewSelectionDidChange(_ notification: Notification) {
            guard !isSettingSelection, let table else { return }
            let row = table.selectedRow
            refreshVisibleRows()
            guard row >= 0, row < parent.count else { return }
            parent.onSelect?(parent.id(row))
        }

        // MARK: Scrolling

        func center(on row: Int, animated: Bool = true) {
            guard let table, row >= 0, row < parent.count, let clip = table.enclosingScrollView?.contentView else { return }
            let rect = table.rect(ofRow: row)
            let visible = clip.bounds.height
            // From the last row, not the table's frame: right after a reload
            // the frame still has the height of the rows before it.
            let limit = max(0, table.rect(ofRow: parent.count - 1).maxY - visible)
            let y = min(max(0, rect.midY - visible / 2), limit)
            // Only a short way is moved: from the first song to one with Z the
            // movement ended a thousandth short, and that is fifty rows.
            if animated, abs(y - clip.bounds.minY) < visible * 4 {
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.2
                    clip.animator().setBoundsOrigin(NSPoint(x: 0, y: y))
                }
            } else {
                clip.scroll(to: NSPoint(x: 0, y: y))
                // The table looks for its heading among the rows that pass by.
                // After a jump "#" stayed over the songs with Z.
                table.floatsGroupRows = false
                table.floatsGroupRows = true
            }
            table.enclosingScrollView?.reflectScrolledClipView(clip)
        }
    }
}

/// A table cell that shows one SwiftUI view and is reused for the next row.
private final class HostingCell: NSView {
    private var host: NSHostingView<AnyView>?

    func show(_ view: AnyView) {
        if let host {
            host.rootView = view
        } else {
            let made = NSHostingView(rootView: view)
            made.sizingOptions = []
            made.frame = bounds
            made.autoresizingMask = [.width, .height]
            addSubview(made)
            host = made
        }
    }
}
