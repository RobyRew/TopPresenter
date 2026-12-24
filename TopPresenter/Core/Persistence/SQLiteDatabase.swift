//
//  SQLiteDatabase.swift
//  TopPresenter
//
//  A connection to an SQLite file and its statements: enough for the search
//  catalogue, and for reading the library store in bulk.
//

import Foundation
import SQLite3

nonisolated final class SQLiteDatabase {

    struct Failure: Error, CustomStringConvertible {
        let code: Int32
        let message: String
        var description: String { "SQLite \(code): \(message)" }
    }

    private let handle: OpaquePointer

    /// `isImmutable`: nobody writes to the file meanwhile, so SQLite needs no
    /// other file beside it. What still is in its journal is not seen.
    init(url: URL, readOnly: Bool, isImmutable: Bool = false) throws {
        var opened: OpaquePointer?
        let flags = readOnly ? SQLITE_OPEN_READONLY : SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE
        let status = isImmutable
            ? sqlite3_open_v2(url.absoluteString + "?immutable=1", &opened, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI | SQLITE_OPEN_NOMUTEX, nil)
            : sqlite3_open_v2(url.path, &opened, flags | SQLITE_OPEN_NOMUTEX, nil)
        guard status == SQLITE_OK, let opened else {
            let message = opened.map { String(cString: sqlite3_errmsg($0)) } ?? "cannot open"
            sqlite3_close_v2(opened)
            throw Failure(code: status, message: message)
        }
        handle = opened
        sqlite3_busy_timeout(handle, 5_000)
    }

    deinit { sqlite3_close_v2(handle) }

    private func failure(_ code: Int32) -> Failure {
        Failure(code: code, message: String(cString: sqlite3_errmsg(handle)))
    }

    func execute(_ sql: String) throws {
        let status = sqlite3_exec(handle, sql, nil, nil, nil)
        guard status == SQLITE_OK else { throw failure(status) }
    }

    /// `body` in one transaction, undone when it throws.
    func transaction<T>(_ body: () throws -> T) throws -> T {
        try execute("begin immediate")
        do {
            let value = try body()
            try execute("commit")
            return value
        } catch {
            try? execute("rollback")
            throw error
        }
    }

    func prepare(_ sql: String) throws -> Statement {
        var statement: OpaquePointer?
        let status = sqlite3_prepare_v2(handle, sql, -1, &statement, nil)
        guard status == SQLITE_OK, let statement else { throw failure(status) }
        return Statement(statement, of: self)
    }

    /// Whether the file has the tables and columns a query names.
    func canRun(_ sql: String) -> Bool { (try? prepare(sql)) != nil }

    /// Every row of a query.
    func each(_ sql: String, _ values: [Value] = [], _ body: (Statement) throws -> Void) throws {
        let statement = try prepare(sql)
        try statement.bind(values)
        while try statement.step() { try body(statement) }
    }

    func columns(of table: String) throws -> Set<String> {
        var names: Set<String> = []
        try each("select name from pragma_table_info(?)", [.text(table)]) { names.insert($0.string(0)) }
        return names
    }

    enum Value {
        case int(Int64), double(Double), text(String), blob(Data), null
    }

    final class Statement {
        private let statement: OpaquePointer
        private let database: SQLiteDatabase
        private static let copy = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

        fileprivate init(_ statement: OpaquePointer, of database: SQLiteDatabase) {
            self.statement = statement
            self.database = database
        }
        deinit { sqlite3_finalize(statement) }

        func bind(_ values: [Value]) throws {
            for (index, value) in values.enumerated() {
                let at = Int32(index + 1)
                let status: Int32
                switch value {
                case .int(let v): status = sqlite3_bind_int64(statement, at, v)
                case .double(let v): status = sqlite3_bind_double(statement, at, v)
                case .text(let v): status = sqlite3_bind_text(statement, at, v, -1, Self.copy)
                case .blob(let v):
                    status = v.withUnsafeBytes { sqlite3_bind_blob64(statement, at, $0.baseAddress, UInt64(v.count), Self.copy) }
                case .null: status = sqlite3_bind_null(statement, at)
                }
                guard status == SQLITE_OK else { throw database.failure(status) }
            }
        }

        /// True while there is a row to read.
        func step() throws -> Bool {
            let status = sqlite3_step(statement)
            switch status {
            case SQLITE_ROW: return true
            case SQLITE_DONE: return false
            default: throw database.failure(status)
            }
        }

        /// Runs a statement that returns nothing, ready to be run again.
        func run(_ values: [Value]) throws {
            sqlite3_reset(statement)
            try bind(values)
            _ = try step()
            sqlite3_reset(statement)
        }

        func reset() { sqlite3_reset(statement) }

        var columnCount: Int32 { sqlite3_column_count(statement) }
        func columnName(_ column: Int32) -> String { sqlite3_column_name(statement, column).map { String(cString: $0) } ?? "" }

        func int(_ column: Int32) -> Int64 { sqlite3_column_int64(statement, column) }
        func double(_ column: Int32) -> Double { sqlite3_column_double(statement, column) }
        func string(_ column: Int32) -> String {
            sqlite3_column_text(statement, column).map { String(cString: $0) } ?? ""
        }
        func data(_ column: Int32) -> Data {
            guard let bytes = sqlite3_column_blob(statement, column) else { return Data() }
            return Data(bytes: bytes, count: Int(sqlite3_column_bytes(statement, column)))
        }
        func uuid(_ column: Int32) -> UUID? {
            guard sqlite3_column_bytes(statement, column) == 16,
                  let bytes = sqlite3_column_blob(statement, column) else { return nil }
            return UUID(uuid: bytes.loadUnaligned(as: uuid_t.self))
        }
        func isNull(_ column: Int32) -> Bool { sqlite3_column_type(statement, column) == SQLITE_NULL }
    }
}

nonisolated extension UUID {
    var sqliteBlob: Data { withUnsafeBytes(of: uuid) { Data($0) } }
}
