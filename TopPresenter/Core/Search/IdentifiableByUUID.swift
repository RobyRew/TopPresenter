//
//  IdentifiableByUUID.swift
//  TopPresenter
//
//  Fetching one row by its id: a #Predicate needs a concrete key path.
//

import Foundation
import SwiftData

protocol IdentifiableByUUID: PersistentModel {
    static func predicate(forID id: UUID) -> Predicate<Self>
}

extension Song: IdentifiableByUUID {
    static func predicate(forID id: UUID) -> Predicate<Song> { #Predicate { $0.id == id } }
}

extension MediaItem: IdentifiableByUUID {
    static func predicate(forID id: UUID) -> Predicate<MediaItem> { #Predicate { $0.id == id } }
}

extension PresentationSlide: IdentifiableByUUID {
    static func predicate(forID id: UUID) -> Predicate<PresentationSlide> { #Predicate { $0.id == id } }
}

extension ServiceSchedule: IdentifiableByUUID {
    static func predicate(forID id: UUID) -> Predicate<ServiceSchedule> { #Predicate { $0.id == id } }
}

extension BibleModule: IdentifiableByUUID {
    static func predicate(forID id: UUID) -> Predicate<BibleModule> { #Predicate { $0.id == id } }
}

extension SongCollection: IdentifiableByUUID {
    static func predicate(forID id: UUID) -> Predicate<SongCollection> { #Predicate { $0.id == id } }
}

extension ModelContext {
    /// The row with this id, read alone.
    func model<T: IdentifiableByUUID>(_ type: T.Type, id: UUID) -> T? {
        var descriptor = FetchDescriptor<T>(predicate: T.predicate(forID: id))
        descriptor.fetchLimit = 1
        return (try? fetch(descriptor))?.first
    }
}
