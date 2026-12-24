//
//  BibleFormatTests.swift
//  TopPresenterTests
//
//  What each Bible format's own markup becomes: text, headings, notes,
//  references, red letter, Strong's numbers, verse numbers.
//

import Testing
import Foundation
import SQLite3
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

extension OSISFormatTests {
    private func verses(_ body: String, book: String = "Gen") async throws -> BibleImportChapter {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <osis xmlns="http://www.bibletechnologies.net/2003/OSIS/namespace"><osisText osisIDWork="T" xml:lang="en">
        <div type="book" osisID="\(book)">\(body)</div></osisText></osis>
        """
        let url = try write(xml, ext: "xml")
        defer { try? FileManager.default.removeItem(at: url) }
        return try #require(try await OSISBibleImporter().parse(fileURL: url).books.first?.chapters.first)
    }

    @Test func theNumberComesFromTheOsisIDAndSeveralVersesKeepTheirRange() async throws {
        let chapter = try await verses("""
        <chapter osisID="Gen.1" sID="c1"/>
        <verse osisID="Gen.1.1" sID="Gen.1.1"/>One<verse eID="Gen.1.1"/>
        <verse osisID="Gen.1.2 Gen.1.3" sID="Gen.1.2-3"/>Two and three<verse eID="Gen.1.2-3"/>
        <verse osisID="Gen.1.4" sID="v4"/>Four<verse eID="v4"/>
        <chapter eID="c1"/>
        """)
        #expect(chapter.verses.map(\.verseNumber) == [1, 2, 4])
        #expect(chapter.verses.map(\.verseEnd) == [nil, 3, nil])
    }

    @Test func poetryLinesAndBreaksSeparateWords() async throws {
        let chapter = try await verses("""
        <chapter osisID="Ps.1"><verse osisID="Ps.1.1"><lg><l>Blessed is the man</l><l>that walketh not</l></lg></verse>\
        <verse osisID="Ps.1.2">But his delight<lb/>is in the law</verse></chapter>
        """, book: "Ps")
        #expect(chapter.verses.map(\.text) == ["Blessed is the man that walketh not", "But his delight is in the law"])
    }

    @Test func aPsalmTitleInsideItsFirstVerseIsAHeadingBeforeIt() async throws {
        let chapter = try await verses("""
        <chapter osisID="Ps.3"><verse osisID="Ps.3.1"><title type="psalm" canonical="true">A Psalm of David.</title>LORD, how are they increased</verse>\
        <verse osisID="Ps.3.2">Many there be</verse></chapter>
        """, book: "Ps")
        #expect(chapter.headings?.map(\.text) == ["A Psalm of David."])
        #expect(chapter.headings?.first?.beforeVerse == 1)
        #expect(chapter.verses.first?.text == "LORD, how are they increased")
    }
}

@Suite("Zefania — titles, notes, Strong's numbers")
struct ZefaniaFormatTests {
    private func parse(_ chapter: String, book: Int = 1) async throws -> BibleImportResult {
        let url = try write("""
        <?xml version="1.0" encoding="UTF-8"?>
        <XMLBIBLE biblename="Test"><INFORMATION><identifier>T</identifier></INFORMATION>
        <BIBLEBOOK bnumber="\(book)"><CHAPTER cnumber="3">\(chapter)</CHAPTER></BIBLEBOOK></XMLBIBLE>
        """, ext: "xml")
        defer { try? FileManager.default.removeItem(at: url) }
        return try await ZefaniaBibleImporter().parse(fileURL: url)
    }

    @Test func aPrologueAndACaptionAreHeadings() async throws {
        let result = try await parse("""
        <PROLOG vref="1">A Psalm of David.</PROLOG><VERS vnumber="1">LORD, how are they increased</VERS>\
        <CAPTION vref="2">Many</CAPTION><VERS vnumber="2">Many there be</VERS>
        """, book: 19)
        let chapter = try #require(result.books.first?.chapters.first)
        #expect(chapter.verses.map(\.text) == ["LORD, how are they increased", "Many there be"])
        #expect(chapter.headings?.map(\.beforeVerse) == [1, 2])
    }

    @Test func strongsNumbersTakeTheLetterOfTheirTestament() async throws {
        let verse = "<VERS vnumber=\"1\">In the <gr str=\"7225\">beginning</gr><NOTE>Or first</NOTE> God</VERS>"
        let old = try #require(try await parse(verse).books.first?.chapters.first?.verses.first)
        #expect(old.text == "In the beginning God")
        #expect(old.runs?.compactMap(\.strong) == ["H7225"])
        #expect(old.footnotes?.map(\.text) == ["Or first"])
        let new = try #require(try await parse(verse, book: 40).books.first?.chapters.first?.verses.first)
        #expect(new.runs?.compactMap(\.strong) == ["G7225"])
    }

    @Test func aFileWithoutALanguageDoesNotClaimOne() async throws {
        #expect(try await parse("<VERS vnumber=\"1\">x</VERS>").language.isEmpty)
    }
}

@Suite("Unbound — book indexes, sub-verses, mapped files")
struct UnboundFormatTests {
    @Test func theTranslationsOwnNumbersAreReadFromAMappedFile() async throws {
        let text = "#name\tT\n#language\tron\n#columns\tnrsva_book_index\tnrsva_chapter\tnrsva_verse\torig_book_index\torig_chapter\torig_verse\torig_subverse\torder_by\ttext\n"
            + "19O\t3\t1\t19O\t3\t2\t\t10\tDoamne\n"
            + "\t\t\t19O\t3\t1\t\t5\tUn psalm\n"
        let url = try write(text, ext: "txt")
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(ImportService.detectBibleFormat(fileURL: url) == .unboundBible)
        let result = try await UnboundBibleImporter().parse(fileURL: url)
        #expect(result.language == "ron")
        let verses = try #require(result.books.first?.chapters.first?.verses)
        #expect(verses.map(\.verseNumber) == [1, 2])
        #expect(verses.map(\.text) == ["Un psalm", "Doamne"])
    }

    /// Written in the order of the NRSVA, whose verse 17 is verse 15 here.
    @Test func versesComeInTheTranslationsOwnOrder() async throws {
        let rows = [("16", "16", "30", "c"), ("17", "15", "20", "b"), ("18", "17", "", "d"), ("14", "14", "10", "a")]
        let text = "#columns\torig_book_index\tnrsva_verse\torig_chapter\torig_verse\torder_by\ttext\n"
            + rows.map { "40N\t\($0.0)\t2\t\($0.1)\t\($0.2)\t\($0.3)" }.joined(separator: "\n")
        let url = try write(text, ext: "txt")
        defer { try? FileManager.default.removeItem(at: url) }
        let verses = try #require(try await UnboundBibleImporter().parse(fileURL: url).books.first?.chapters.first?.verses)
        #expect(verses.map(\.text) == ["a", "b", "d", "c"], "a row without its place stays after the one above it")
    }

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

    private func chapter(_ usfm: String) async throws -> BibleImportChapter {
        try #require(try await parse(usfm).books.first?.chapters.first)
    }

    @Test func aNoteMayStartALineAndRunOverTheNext() async throws {
        let chapter = try await chapter("""
        \\id JHN
        \\c 3
        \\v 16 For God so loved the world,
        \\f + \\fr 3:16 \\ft Greek kosmos\\f* that he gave his only Son.
        \\v 17 For God sent not his Son\\f + \\fr 3:17 \\ft Or
        condemn\\f* to condemn the world.
        """)
        #expect(chapter.verses.map(\.text) == ["For God so loved the world, that he gave his only Son.",
                                               "For God sent not his Son to condemn the world."])
        #expect(chapter.verses.map { $0.footnotes?.count } == [1, 1])
        #expect(chapter.verses.last?.footnotes?.first?.text == "Or condemn")
    }

    @Test func whatIsNotScriptureStaysOutOfTheVerse() async throws {
        let chapter = try await chapter("""
        \\id PSA
        \\c 54
        \\v 1 \\va 3\\va* Save me by your power, O God;
        \\v 2 \\qt-s |sid="q1" who="Pilate"\\*Are you the king?\\qt-e |eid="q1"\\*
        \\v 3 They left their nets.\\fig At once they left|src="a.jpg" size="span" ref="1.18"\\fig*
        \\v 4 \\bdit Holy\\bdit* is he
        """)
        #expect(chapter.verses.map(\.text) == ["Save me by your power, O God;", "Are you the king?", "They left their nets.", "Holy is he"])
    }

    @Test func aPsalmTitleIsAHeadingAndABridgeKeepsItsEnd() async throws {
        let chapter = try await chapter("""
        \\id PSA
        \\c 3
        \\d A Psalm of David, when he fled from Absalom his son.
        \\v 1-2 LORD, how are they increased that trouble me!
        \\v 3 But thou
        """)
        #expect(chapter.headings?.map(\.text) == ["A Psalm of David, when he fled from Absalom his son."])
        #expect(chapter.headings?.first?.beforeVerse == 1)
        #expect(chapter.verses.map(\.verseNumber) == [1, 3])
        #expect(chapter.verses.first?.verseEnd == 2)
    }

    /// They were lost before the first chapter, and shown at the end of the
    /// chapter before any other.
    @Test func aHeadingAboveAChapterNumberBelongsToThatChapter() async throws {
        let chapters = try #require(try await parse("""
        \\id PSA
        \\mt1 Psalms
        \\ms1 BOOK 1
        \\c 1
        \\v 1 Blessed is the man
        \\ms1 BOOK 2
        \\c 42
        \\d A Maskil.
        \\v 1 As the hart panteth
        """).books.first?.chapters)
        #expect(chapters.map { $0.headings?.map(\.text) } == [["BOOK 1"], ["BOOK 2", "A Maskil."]])
        #expect(chapters.map { $0.headings?.first?.beforeVerse } == [1, 1])
    }

    @Test func redLetterAndStrongsNumbersAreRuns() async throws {
        let chapter = try await chapter("""
        \\id JHN
        \\c 8
        \\v 12 And \\wj I am the \\w light|strong="G5457" x-morph="N-NSN"\\w* of the world\\wj*, he said.
        """)
        let verse = try #require(chapter.verses.first)
        #expect(verse.text == "And I am the light of the world, he said.")
        #expect(verse.hasWordsOfChrist)
        let runs = try #require(verse.runs)
        #expect(runs.map(\.text).joined() == verse.text, "the runs are the verse")
        let light = try #require(runs.first { $0.strong == "G5457" })
        #expect(light.text == "light" && light.kind == "woc" && light.morph == "N-NSN")
    }

    @Test func severalBooksInOneFileKeepTheirOwnNames() async throws {
        let result = try await parse("""
        \\id GEN
        \\h Génesis
        \\toc1 El Primer Libro de Moisés, llamado Génesis
        \\c 1
        \\v 1 En el principio creó Dios los cielos y la tierra.
        \\id EXO
        \\h Éxodo
        \\c 1
        \\v 1 Estos son los nombres.
        """)
        #expect(result.books.map(\.name) == ["Génesis", "Éxodo"])
        #expect(result.abbreviation.isEmpty, "a name was cut to six letters and matched other Bibles")
        #expect(BibleLanguageDetection.language(of: result) == "es")
    }

    @Test func aFolderIsOneBibleOnlyWhenNoBookIsThereTwice() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        func book(_ code: String, _ file: String) throws {
            try "\\id \(code) x\n\\c 1\n\\v 1 Words of \(file).".write(to: folder.appending(path: file), atomically: true, encoding: .utf8)
        }
        try book("GEN", "kjv.usfm")
        try book("EXO", "asv.usfm")
        #expect(ImportService.detectBibleFormat(fileURL: folder) == .usfm)
        #expect(ImportScanner.scan([folder]).files.count == 1)
        try book("GEN", "asv.usfm")
        try "{\"format\":\"TopPresenter Bible\",\"books\":[]}".write(to: folder.appending(path: "c.tpbible"), atomically: true, encoding: .utf8)
        #expect(ImportService.detectBibleFormat(fileURL: folder) == nil)
        #expect(Set(ImportScanner.scan([folder]).files.map(\.lastPathComponent)) == ["kjv.usfm", "asv.usfm", "c.tpbible"])
    }
}

@Suite("MySword and MyBible — tags and tables")
struct SQLiteBibleTests {
    @Test func aReferenceInItsTagDoesNotSwallowTheVerse() {
        let verse = MySwordGBF.parse("In the beginning<RX43.1.1> God created the heaven and the earth.")
        #expect(verse.text == "In the beginning God created the heaven and the earth.")
        #expect(verse.crossRefs.flatMap(\.targets) == ["John.1.1"])
        #expect(MySwordGBF.parse("<RX43.1.1>In the beginning God created.").text == "In the beginning God created.")
        #expect(MySwordGBF.parse("In the beginning<RX>Gen 1:1<Rx> God").crossRefs.flatMap(\.targets) == ["Gen 1:1"])
    }

    @Test func aTagThatIsNeverClosedLosesNoWords() {
        #expect(MySwordGBF.parse("In the beginning <RF>God created").text == "In the beginning God created")
        #expect(MySwordGBF.parse("<TS1>The Creation<Ts>In the beginning").headings == ["The Creation"])
        #expect(MySwordGBF.parse("a<CM>b <i>c</i>&rsquo;s <RF q=2>note<Rf>d").text == "a b c’s d")
        #expect(MySwordGBF.parse("a <RF q=2>note<Rf>d").footnotes.first?.marker == "2")
    }

    @Test func interlinearBlocksAreWordsWithTheirMeaning() throws {
        let verse = MySwordGBF.parse("<Q><H>בְּרֵאשִׁית<h><X>bereshit<x><WH7225><E>in the beginning<e><q><Q><H>בָּרָא<h><WH1254><E>created<e><q>")
        let runs = try #require(verse.runs).filter { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }
        #expect(verse.text == "בְּרֵאשִׁית בָּרָא")
        #expect(runs.compactMap(\.strong) == ["H7225", "H1254"])
        #expect(runs.compactMap(\.gloss) == ["in the beginning", "created"])
    }

    private func database(_ sql: String, ext: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).\(ext)")
        try SQLiteDatabase(url: url, readOnly: false).execute(sql)
        return url
    }

    @Test func mySwordFile() async throws {
        let url = try database("""
            create table Details (Description text, Abbreviation text, Comments text, Version text);
            insert into Details values ('Test Bible', 'TB', '<p>About</p>', '1');
            create table Bible (Book int, Chapter int, Verse int, Scripture text);
            insert into Bible values (1,1,1,'<TS>Creation<Ts>In the beginning'), (43,3,16,'<FR>For God<Fr> so loved'), (43,3,17,'');
            """, ext: "bbl.mybible")
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(ImportService.detectBibleFormat(fileURL: url) == .mySword)
        let result = try await MySwordBibleImporter().parse(fileURL: url)
        #expect(result.moduleName == "Test Bible" && result.abbreviation == "TB" && result.about == "About")
        #expect(result.books.map(\.bookNumber) == [1, 43])
        #expect(result.books[0].chapters[0].headings?.first?.text == "Creation")
        #expect(result.books[1].chapters[0].verses.map(\.verseNumber) == [16])
        #expect(result.hasWordsOfChrist)
    }

    /// Written with a journal, a module asks for a file beside it also to be
    /// read, and none may be made there.
    @Test func aModuleWithAJournalIsReadWhereNothingCanBeWritten() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "wal \(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "Probă #1.bbl.mybible")
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path)
            try? FileManager.default.removeItem(at: folder)
        }
        try SQLiteDatabase(url: url, readOnly: false).execute("""
            pragma journal_mode = wal;
            create table Bible (Book int, Chapter int, Verse int, Scripture text);
            insert into Bible values (43, 3, 16, 'Fiindcă atât de mult');
            """)
        for ending in ["-wal", "-shm"] { try? FileManager.default.removeItem(atPath: url.path + ending) }
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
        #expect(throws: SQLiteDatabase.Failure.self) { try SQLiteDatabase(url: url, readOnly: true).execute("select count(*) from Bible") }
        let result = try await MySwordBibleImporter().parse(fileURL: url)
        #expect(result.books.first?.chapters.first?.verses.first?.text == "Fiindcă atât de mult")
    }

    @Test func myBibleFileCountsItsBooksInTens() async throws {
        let url = try database("""
            create table info (name text, value text);
            insert into info values ('description', 'Biblia'), ('language', 'ro'), ('right_to_left', 'false');
            create table books (book_number int, short_name text, long_name text);
            insert into books values (10,'Gen','Geneza'), (500,'In','Ioan'), (170,'Tob','Tobit');
            create table verses (book_number int, chapter int, verse int, text text);
            insert into verses values (10,1,1,'La început<S>7225</S><pb/>Dumnezeu'), (500,3,16,'<J>Fiindcă</J><f>[1]</f> atât'), (170,1,1,'Cartea');
            """, ext: "SQLite3")
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(ImportService.detectBibleFormat(fileURL: url) == .mySword)
        let result = try await MySwordBibleImporter().parse(fileURL: url)
        #expect(result.moduleName == "Biblia" && result.language == "ro")
        #expect(result.books.map(\.bookNumber) == [1, 43, 67])
        #expect(result.books.map(\.name) == ["Geneza", "Ioan", "Tobit"])
        #expect(result.books[0].chapters[0].verses.first?.text == "La început Dumnezeu")
        #expect(result.books[0].chapters[0].verses.first?.runs?.compactMap(\.strong) == ["H7225"])
        #expect(result.books[1].chapters[0].verses.first?.text == "Fiindcă atât")
        #expect(result.books[1].chapters[0].verses.first?.hasWordsOfChrist == true)
    }
}
