//
//  BibleFormatTests.swift
//  TopPresenterTests
//
//  OSIS milestone files and book boundaries, Unbound book indexes and
//  sub-verses, USFM notes, mid-line verses and book codes.
//

import Testing
import Foundation
@testable import TopPresenter

private func write(_ text: String, ext: String) throws -> URL {
    let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).\(ext)")
    try text.write(to: url, atomically: true, encoding: .utf8)
    return url
}

@Suite("OSIS — milestones, book boundaries, canonical numbers")
struct OSISFormatTests {
    @Test func milestoneVersesImport() async throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <osis xmlns="http://www.bibletechnologies.net/2003/OSIS/namespace">
          <osisText osisIDWork="T" xml:lang="en">
            <div type="book" osisID="John">
              <chapter osisID="John.3" sID="John.3"/>
              <div type="section"><title>God's love</title>
              <p><verse osisID="John.3.16" sID="John.3.16"/>For God so loved the world<verse eID="John.3.16"/>
              <verse osisID="John.3.17" sID="John.3.17"/>For God sent not his Son<verse eID="John.3.17"/></p>
              </div>
              <div type="section">
              <p><verse osisID="John.3.18" sID="John.3.18"/>He that believeth<verse eID="John.3.18"/></p>
              </div>
              <chapter eID="John.3"/>
            </div>
          </osisText>
        </osis>
        """
        let url = try write(xml, ext: "xml")
        defer { try? FileManager.default.removeItem(at: url) }
        let result = try await OSISBibleImporter().parse(fileURL: url)

        #expect(result.books.count == 1, "each closing section div used to start another book")
        let book = try #require(result.books.first)
        #expect(book.bookNumber == 43, "an NT-only file numbered John 1")
        #expect(book.testament == "NT")
        let verses = try #require(book.chapters.first?.verses)
        #expect(verses.map(\.verseNumber) == [16, 17, 18])
        #expect(verses.first?.text == "For God so loved the world")
    }

    @Test func aQuoteEndWithoutWhoStillEndsTheWordsOfChrist() async throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <osis xmlns="http://www.bibletechnologies.net/2003/OSIS/namespace">
          <osisText osisIDWork="T" xml:lang="en">
            <div type="book" osisID="Matt">
              <chapter osisID="Matt.5" sID="Matt.5"/>
              <p><verse osisID="Matt.5.3" sID="Matt.5.3"/><q who="Jesus" sID="q1"/>Blessed are the poor in spirit<q eID="q1"/><verse eID="Matt.5.3"/>
              <verse osisID="Matt.5.4" sID="Matt.5.4"/>And seeing the multitudes<verse eID="Matt.5.4"/></p>
              <chapter eID="Matt.5"/>
            </div>
          </osisText>
        </osis>
        """
        let url = try write(xml, ext: "xml")
        defer { try? FileManager.default.removeItem(at: url) }
        let result = try await OSISBibleImporter().parse(fileURL: url)
        let verses = try #require(result.books.first?.chapters.first?.verses)
        #expect(verses.first?.hasWordsOfChrist == true)
        #expect(verses.last?.hasWordsOfChrist == false, "an end milestone with no who left red letter on")
    }

    @Test func deuterocanonicalBooksKeepTheirOwnNumber() async throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <osis xmlns="http://www.bibletechnologies.net/2003/OSIS/namespace">
          <osisText osisIDWork="T" xml:lang="en">
            <div type="book" osisID="Tob"><chapter osisID="Tob.1"><verse osisID="Tob.1.1">The book of the words of Tobit</verse></chapter></div>
            <div type="book" osisID="Matt"><chapter osisID="Matt.1"><verse osisID="Matt.1.1">The book of the generation</verse></chapter></div>
          </osisText>
        </osis>
        """
        let url = try write(xml, ext: "xml")
        defer { try? FileManager.default.removeItem(at: url) }
        let result = try await OSISBibleImporter().parse(fileURL: url)
        let tobit = try #require(result.books.first { $0.name == "Tobit" })
        #expect(tobit.bookNumber == 67)
        #expect(tobit.testament == "DC")
        #expect(result.books.first { $0.name == "Matthew" }?.bookNumber == 40)
    }
}

@Suite("Unbound — book indexes and sub-verses")
struct UnboundFormatTests {
    @Test func realBookIndexesImport() async throws {
        let text = """
        #name\tTest Bible
        #columns\torig_book_index\torig_chapter\torig_verse\torig_subverse\torder_by\ttext
        43N\t3\t16\t\t10\tFor God so loved the world,
        43N\t3\t17\ta\t20\tFor God sent not his Son
        43N\t3\t17\tb\t30\tto condemn the world.
        67A\t1\t1\t\t40\tThe book of the words of Tobit
        """
        let url = try write(text, ext: "txt")
        defer { try? FileManager.default.removeItem(at: url) }
        let result = try await UnboundBibleImporter().parse(fileURL: url)
        let john = try #require(result.books.first { $0.bookNumber == 43 }, "Int(\"43N\") is nil: every row was skipped")
        let verses = try #require(john.chapters.first?.verses)
        #expect(verses.map(\.verseNumber) == [16, 17], "sub-verses are one verse")
        #expect(verses.last?.text == "For God sent not his Son to condemn the world.")
        #expect(result.books.first { $0.bookNumber == 67 }?.name == "Tobit")
    }
}

@Suite("USFM — notes, mid-line verses, book codes")
struct USFMFormatTests {
    private func parse(_ usfm: String) async throws -> BibleImportResult {
        let url = try write(usfm, ext: "usfm")
        defer { try? FileManager.default.removeItem(at: url) }
        return try await USFMBibleImporter().parse(fileURL: url)
    }

    @Test func notesStayOutOfTheVerseText() async throws {
        let result = try await parse("""
        \\id JHN
        \\c 3
        \\v 16 For God so loved the world,\\f + \\fr 3.16 \\ft Greek: kosmos.\\f* that he gave \\w his|lemma="x" strong="G846"\\w* Son.
        """)
        let verse = try #require(result.books.first?.chapters.first?.verses.first)
        #expect(!verse.text.contains("kosmos"), "the footnote body was projected with the verse")
        #expect(!verse.text.contains("3.16"))
        #expect(!verse.text.contains("strong"))
        #expect(verse.text == "For God so loved the world, that he gave his Son.")
    }

    @Test func aVerseMayStartMidLine() async throws {
        let result = try await parse("""
        \\id PSA
        \\c 1
        \\q1 \\v 1 Blessed is the man
        \\q2 that walketh not \\v 2 But his delight
        \\v 2a is in the law
        """)
        let verses = try #require(result.books.first?.chapters.first?.verses)
        #expect(verses.first?.verseNumber == 1)
        #expect(verses.first?.text == "Blessed is the man that walketh not")
        #expect(verses.contains { $0.verseNumber == 2 && $0.text.hasPrefix("But his delight") })
    }

    @Test func anAcrosticHeadingIsNotVerseText() async throws {
        let result = try await parse("""
        \\id PSA
        \\c 119
        \\v 8 I will keep thy statutes.
        \\qa BETH
        \\v 9 Wherewithal shall a young man cleanse his way
        """)
        let verses = try #require(result.books.first?.chapters.first?.verses)
        #expect(verses.first?.text == "I will keep thy statutes.", "the stanza letter was appended to verse 8")
    }

    @Test func deuterocanonAndFrontMatter() async throws {
        let tobit = try await parse("""
        \\id TOB
        \\c 1
        \\v 1 The book of the words of Tobit
        """)
        #expect(tobit.books.first?.bookNumber == 67, "an unknown code in a one-book file became Genesis")
        #expect(tobit.books.first?.testament == "DC")

        let front = try? await parse("""
        \\id FRT
        \\c 1
        \\v 1 Preface
        """)
        #expect(front?.books.isEmpty ?? true)
    }
}
