import Foundation
import Testing
@testable import SQLiteSyntax

/// Agreement with every precompiled macOS `sqlite3` that sqlite.org still publishes, on which releases can run
/// which syntax.
///
/// For each release in `macos-binaries.json`, the library decides whether each statement in `statements` can run
/// there: `sql(sqliteVersion:options:)` with the release's version and the compile-time options its shell reports.
/// That release's real `sqlite3` then runs the statement, and the two must agree: no syntax error where the library
/// builds it, a syntax error (or another parse-time rejection) where it throws.
///
/// Opt-in, since the first run downloads about 200 MB:
///
///     SQLITE_BINARIES=1 swift test --filter BinaryAgreementTests
///
/// Binaries are cached in `$SQLITE_BINARIES_CACHE` (default `~/Library/Caches/SQLiteSyntaxTests/binaries`), one
/// folder per release, so later runs download nothing. The Apple silicon build is used where there is one,
/// otherwise the Intel build (through Rosetta on Apple silicon). The 32-bit builds (every release before 3.27.0
/// except 3.7.0.1 and 3.7.10) can't run on macOS 10.15 or later, and the 3.23.0 archive has no `sqlite3`; these
/// are reported as known issues.
@Suite(.serialized)
struct BinaryAgreementTests {

    static var enabled: Bool {
        return ProcessInfo.processInfo.environment["SQLITE_BINARIES"] == "1"
    }

    // MARK: The binaries

    /// One release in `macos-binaries.json`, with its downloadable builds.
    struct Binary: Decodable, Sendable, CustomTestStringConvertible {
        /// A downloadable archive (or, before 3.6.21, a gzipped executable).
        struct Build: Decodable, Sendable {
            var url: URL
            /// The download's size, as sqlite.org reported it.
            var bytes: Int
        }

        /// As SQLite writes it, e.g. `3.6.14.1`.
        var version: String
        /// The release date, `YYYY-MM-DD`.
        var date: String
        /// Every release has an Intel build: x86 (32-bit before 3.27.0, apart from 3.7.0.1 and 3.7.10), then x64.
        var intel: Build
        /// From 3.50.3.
        var arm64: Build?

        /// The build the test runs: Apple silicon where there is one.
        var url: URL { (arm64 ?? intel).url }

        var testDescription: String { "\(version) (\(url.lastPathComponent))" }

        /// The release as the library models it (three parts: 3.6.14.1 is 3.6.14).
        var sqliteVersion: SQLiteVersion {
            let parts = version.split(separator: ".").prefix(3).map { Int($0)! }
            return SQLiteVersion(parts[0], parts[1], parts.count > 2 ? parts[2] : 0)
        }
    }

    /// Every release in `macos-binaries.json`, oldest first.
    static func loadBinaries() throws -> [Binary] {
        guard let url = Bundle.module.url(forResource: "macos-binaries", withExtension: "json") else {
            throw CocoaError(.fileNoSuchFile, userInfo: [NSFilePathErrorKey: "macos-binaries.json"])
        }
        return try JSONDecoder().decode([Binary].self, from: Data(contentsOf: url))
    }

    /// Empty if the list can't be read; `binaryListDecodes` reports why.
    static let binaries: [Binary] = (try? loadBinaries()) ?? []

    /// Not opt-in: a list that doesn't decode would otherwise only show up as an opt-in run with no test cases.
    @Test func binaryListDecodes() throws {
        let binaries = try Self.loadBinaries()
        #expect(binaries.count == 199)
        #expect(binaries.first?.version == "3.5.3")
        #expect(binaries.filter { $0.arm64 != nil }.first?.version == "3.50.3")
        #expect(binaries.map(\.date) == binaries.map(\.date).sorted())
    }

    static let cache: URL = {
        if let path = ProcessInfo.processInfo.environment["SQLITE_BINARIES_CACHE"] {
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        return FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("SQLiteSyntaxTests/binaries", isDirectory: true)
    }()

    // MARK: The statements

    /// Run after `schema`, so that names resolve. Old syntax, then roughly by the release that introduced it. The
    /// expected outcome comes from the library, not from this list.
    static let statements: [String] = VersionRequirementTests.cases.map(\.0) + [
        // Long-standing syntax: every release should run these.
        "SELECT a, b FROM t WHERE a > 1 ORDER BY b DESC LIMIT 10 OFFSET 2",
        "SELECT DISTINCT a FROM t GROUP BY a HAVING count(*) > 1",
        "SELECT ALL a AS x FROM t AS y",
        "SELECT * FROM t LEFT OUTER JOIN u ON t.a = u.a",
        "SELECT * FROM t NATURAL JOIN u",
        "SELECT * FROM t CROSS JOIN u",
        "SELECT * FROM t JOIN u USING (a)",
        "SELECT * FROM (SELECT a FROM t) AS s JOIN u ON s.a = u.a",
        "SELECT a FROM t UNION SELECT a FROM u INTERSECT SELECT a FROM t EXCEPT SELECT b FROM u",
        "SELECT a FROM t UNION ALL SELECT a FROM u",
        "SELECT CASE WHEN a THEN 1 ELSE 2 END, CASE a WHEN 1 THEN 'x' END, CAST(a AS TEXT), a COLLATE NOCASE FROM t",
        "SELECT a FROM t WHERE a IN (SELECT a FROM u) AND EXISTS (SELECT 1 FROM u) AND b BETWEEN 1 AND 2",
        "SELECT a FROM t WHERE c LIKE 'x%' ESCAPE '!' AND b GLOB 'y*' AND a NOT IN (1, 2) AND b IS NOT NULL",
        "SELECT a FROM t WHERE a ISNULL OR b NOTNULL OR c NOT NULL",
        "SELECT x'00ff', -1.5e3, NULL, 'it''s', ?, ?1, :name, @n, $v",
        "SELECT count(DISTINCT a), max(a), abs(-1) FROM t",
        "SELECT CURRENT_TIMESTAMP, CURRENT_DATE, CURRENT_TIME",
        "SELECT a FROM t LIMIT 1, 2",
        "SELECT a FROM t WHERE a = 1 COLLATE BINARY ORDER BY 1",
        "SELECT ~a, -a, +a, NOT a, a || b, a % 2, a << 1, a >> 1, a & b, a | b FROM t",
        "INSERT INTO t (a, b) VALUES (1, 2)",
        "INSERT OR REPLACE INTO t SELECT * FROM u",
        "INSERT INTO t DEFAULT VALUES",
        "REPLACE INTO t VALUES (1, 2, 3)",
        "UPDATE OR IGNORE t SET a = 1, b = b + 1 WHERE c IS NULL",
        "DELETE FROM t WHERE a NOT NULL",
        "CREATE TABLE IF NOT EXISTS w (a INTEGER PRIMARY KEY AUTOINCREMENT, b TEXT NOT NULL DEFAULT 'x' UNIQUE, c REFERENCES t (a) ON DELETE CASCADE, CHECK (b != ''))",
        "CREATE TABLE w (a, b, PRIMARY KEY (a, b) ON CONFLICT REPLACE)",
        "CREATE TABLE w (\"a b\" [c d], `e` VARCHAR(10), f DECIMAL(10, 2))",
        "CREATE TABLE w (a TEXT DEFAULT -'hello', b DEFAULT (1 + 2), c DEFAULT CURRENT_TIMESTAMP)",
        "CREATE TEMP TABLE w AS SELECT * FROM t",
        "CREATE UNIQUE INDEX IF NOT EXISTS j ON t (a COLLATE NOCASE DESC, b)",
        "CREATE VIEW IF NOT EXISTS w AS SELECT a FROM t",
        "CREATE TRIGGER g AFTER INSERT ON t FOR EACH ROW WHEN new.a > 0 BEGIN UPDATE u SET a = new.a; END",
        "CREATE TRIGGER g INSTEAD OF DELETE ON v BEGIN DELETE FROM t WHERE a = old.a; END",
        "CREATE TRIGGER g BEFORE UPDATE OF a ON t BEGIN SELECT RAISE(ABORT, 'no'); END",
        "DROP TABLE IF EXISTS u",
        "DROP INDEX IF EXISTS i",
        "DROP VIEW IF EXISTS v",
        "DROP TRIGGER IF EXISTS g",
        "ALTER TABLE t RENAME TO w",
        "ALTER TABLE t ADD COLUMN d INTEGER DEFAULT 0",
        "BEGIN IMMEDIATE TRANSACTION",
        "BEGIN EXCLUSIVE",
        "COMMIT",
        "END TRANSACTION",
        "ROLLBACK",
        "PRAGMA cache_size = 1000",
        "PRAGMA main.table_info(t)",
        "PRAGMA foreign_keys = ON",
        "ATTACH DATABASE ':memory:' AS other",
        "DETACH DATABASE other",
        "ANALYZE",
        "ANALYZE t",
        "REINDEX",
        "REINDEX t",
        "VACUUM",
        "EXPLAIN SELECT a FROM t",
        "EXPLAIN QUERY PLAN SELECT a FROM t",
        // Dated syntax.
        "SAVEPOINT sp",                                                             // 3.6.8
        "RELEASE SAVEPOINT sp",
        "ROLLBACK TRANSACTION TO SAVEPOINT sp",
        "SELECT a FROM t NOT INDEXED",                                              // 3.6.4
        "INSERT INTO t VALUES (1, 2, 3), (4, 5, 6)",                                // 3.7.11
        "CREATE INDEX j ON t (a) WHERE b > 0",                                      // 3.8.0
        "CREATE TABLE w (a PRIMARY KEY, b) WITHOUT ROWID",                          // 3.8.2
        "WITH RECURSIVE c(x) AS (SELECT 1 UNION ALL SELECT x + 1 FROM c LIMIT 5) SELECT x FROM c",  // 3.8.3
        "SELECT * FROM (VALUES (1, 2), (3, 4))",
        "SELECT 0x1F, -0x10",                                                       // 3.8.6
        "CREATE VIEW w (x, y) AS SELECT a, b FROM t",                               // 3.9.0
        "CREATE INDEX j ON t (a + b)",                                              // 3.9.0
        "SELECT * FROM pragma_table_info('t')",                                     // 3.9.0 (table-valued functions)
        "SELECT * FROM t WHERE (a, b) = (1, 2)",                                    // 3.15.0
        "SELECT * FROM t WHERE (a, b) IN (SELECT a, b FROM u)",
        "INSERT INTO p (a, b) VALUES (1, 2) ON CONFLICT (a) DO UPDATE SET b = excluded.b",  // 3.24.0
        "INSERT INTO p (a, b) VALUES (1, 2) ON CONFLICT DO NOTHING",
        "INSERT INTO p (a) VALUES (1) ON CONFLICT (a) WHERE a > 0 DO NOTHING",
        "SELECT a, row_number() OVER (PARTITION BY b ORDER BY c) FROM t",           // 3.25.0
        "SELECT sum(a) OVER w FROM t WINDOW w AS (ORDER BY b)",
        "SELECT sum(a) OVER (ORDER BY b ROWS BETWEEN 1 PRECEDING AND 1 FOLLOWING) FROM t",
        "VACUUM INTO 'copy.db'",                                                    // 3.27.0
        "SELECT sum(a) OVER (ORDER BY b GROUPS BETWEEN 1 PRECEDING AND CURRENT ROW EXCLUDE TIES) FROM t",  // 3.28.0
        "SELECT sum(a) OVER (ORDER BY b RANGE 2 PRECEDING) FROM t",
        "SELECT a FROM t ORDER BY a NULLS FIRST",                                   // 3.30.0
        "CREATE TABLE w (a INTEGER, b AS (a * 2) VIRTUAL)",                         // 3.31.0
        "CREATE TABLE w (a INTEGER, b INTEGER GENERATED ALWAYS AS (1) STORED)",
        "UPDATE t SET a = u.a FROM u WHERE t.b = u.b",                              // 3.33.0
        "INSERT INTO t VALUES (1, 2, 3) RETURNING a, b AS x",                       // 3.35.0
        "UPDATE t SET a = 1 RETURNING *",
        "WITH c AS NOT MATERIALIZED (SELECT 1) SELECT * FROM c",
        "INSERT INTO p (a, b) VALUES (1, 2) ON CONFLICT (a) DO NOTHING ON CONFLICT DO NOTHING",
        "CREATE TABLE w (a INTEGER PRIMARY KEY) STRICT",                            // 3.37.0
        "CREATE TABLE w (a INTEGER PRIMARY KEY, b) STRICT, WITHOUT ROWID",
        "SELECT * FROM t RIGHT JOIN u ON t.a = u.a",                                // 3.39.0
        "SELECT * FROM t FULL OUTER JOIN u USING (a)",
        "SELECT a FROM t WHERE a IS DISTINCT FROM b",
        "SELECT group_concat(a ORDER BY b) FROM t",                                 // 3.44.0
        "SELECT 1_000_000",                                                         // 3.46.0
        // Needs compile-time options the official shells may lack.
        "SELECT percentile_cont(0.5) WITHIN GROUP (ORDER BY a) FROM t",             // ENABLE_ORDERED_SET_AGGREGATES
        "DELETE FROM t ORDER BY a LIMIT 1",                                         // ENABLE_UPDATE_DELETE_LIMIT
        "UPDATE t SET a = 1 LIMIT 1",
    ]

    /// Run before each statement, so that the names it uses resolve. Valid in every release on the list.
    static let schema = """
        CREATE TABLE t (a, b, c);
        CREATE TABLE u (a, b, c);
        CREATE TABLE p (id INTEGER PRIMARY KEY, a UNIQUE, b);
        CREATE INDEX i ON t (a);
        CREATE VIEW v AS SELECT a, b FROM t;

        """

    /// Errors that mean a release can't run a statement's syntax: parse-time rejections (as for the corpus), and
    /// features a release recognises but doesn't support yet.
    static let rejectionMessages = CorpusTests.rejectionMessages + [
        "RIGHT and FULL OUTER JOINs are not currently supported",   // before 3.39.0
    ]

    // MARK: The test

    @Test(.enabled(if: enabled, "set SQLITE_BINARIES=1 (downloads about 200 MB once)"), arguments: binaries)
    func agreesWithEveryReleaseOnWhatItCanRun(_ binary: Binary) async throws {
        let executable: URL
        do {
            executable = try await Self.executable(for: binary)
        } catch let error as DownloadError where error.missingShell {
            // sqlite.org's 3.23.0 archive holds only sqlite3_expert.
            withKnownIssue("sqlite.org's macOS archive for \(binary.version) has no sqlite3") { throw error }
            return
        }

        // Releases that can't run on this Mac (32-bit builds) are reported, not counted as agreement.
        let identity: Shell.Result
        do {
            identity = try Shell.run(executable, input: "SELECT sqlite_version();\nPRAGMA compile_options;\n")
        } catch {
            // posix_spawn fails with EBADARCH ("bad CPU type in executable") for 32-bit and PowerPC builds.
            let architecture = Shell.architecture(of: executable)
            guard (error as NSError).code == Int(EBADARCH) || architecture.contains("i386") || architecture.contains("ppc") else {
                throw error
            }
            withKnownIssue("sqlite3 \(binary.version) can't run on this Mac: \(architecture)") { throw error }
            return
        }
        let lines = identity.output.split(separator: "\n").map(String.init)
        #expect(lines.first == binary.version, "\(executable.path) reports \(lines.first ?? "nothing")")
        // `PRAGMA compile_options` exists from 3.6.23; earlier shells print nothing for it (a default build).
        let options = Set(lines.dropFirst().map { line in
            let parts = line.split(separator: "=", maxSplits: 1).map(String.init)
            return SQLiteOption(name: parts[0], value: parts.count > 1 ? parts[1] : nil)
        })

        let mismatches = Shell.concurrentMap(Self.statements) { sql -> String? in
            Self.mismatch(for: sql, release: binary.sqliteVersion, options: options, executable: executable)
        }.compactMap { $0 }
        #expect(mismatches.isEmpty, """
            \(mismatches.count) of \(Self.statements.count) statements disagree with sqlite3 \(binary.version):
            \(mismatches.joined(separator: "\n"))
            """)
    }

    /// nil if the library and the release agree on `sql`, else a description of the disagreement.
    static func mismatch(for sql: String, release: SQLiteVersion, options: Set<SQLiteOption>, executable: URL) -> String? {
        let statement: SQLStatement
        do {
            statement = try SQLStatement(parsing: sql)
        } catch {
            return "doesn't parse: \(sql) (\(error))"
        }
        let expected: Bool
        let reason: String
        do {
            _ = try statement.sql(sqliteVersion: release, options: options)
            expected = true
            reason = "the library builds it"
        } catch {
            expected = false
            reason = "the library throws \(error)"
        }
        // Run the SQL the library writes: that's what users of the library execute.
        guard let built = try? statement.sql(sqliteVersion: nil, options: nil) else { return "doesn't build: \(sql)" }
        var message: String
        do {
            message = try Shell.run(executable, input: schema + built + ";\n").error
                .trimmingCharacters(in: .whitespacesAndNewlines)
            // `CREATE TABLE t …` clashes with the schema, and "already exists" says nothing about the syntax:
            // run it again on its own.
            if message.contains("already exists") {
                message = try Shell.run(executable, input: built + ";\n").error.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        } catch {
            return "couldn't run: \(error)"
        }
        let actual = !rejectionMessages.contains { message.contains($0) }
        guard actual != expected else { return nil }
        let outcome = actual ? (message.isEmpty ? "runs" : "is accepted (\(message))") : "rejects it (\(message))"
        return "  \(built)\n      \(reason) (minimum \(statement.minimumRequiredVersion)), but sqlite3 \(outcome)"
    }

    // MARK: Downloading

    /// The release's `sqlite3`, downloaded and unpacked into the cache the first time.
    static func executable(for binary: Binary) async throws -> URL {
        let folder = cache.appendingPathComponent(binary.version, isDirectory: true)
        let executable = folder.appendingPathComponent("sqlite3")
        if FileManager.default.isExecutableFile(atPath: executable.path) { return executable }

        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let (data, response) = try await URLSession.shared.data(from: binary.url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw DownloadError(url: binary.url, detail: "HTTP \((response as? HTTPURLResponse)?.statusCode ?? 0)")
        }
        let archive = folder.appendingPathComponent(binary.url.lastPathComponent)
        try data.write(to: archive)
        defer { try? FileManager.default.removeItem(at: archive) }

        if archive.pathExtension == "gz" {
            // sqlite3-3.X.Y-osx-x86.bin.gz: the executable itself, gzipped.
            let unzipped = try Shell.run(URL(fileURLWithPath: "/usr/bin/gunzip"), arguments: ["-c", archive.path], input: "")
            try unzipped.outputData.write(to: executable)
        } else {
            let unpacked = folder.appendingPathComponent("unpacked", isDirectory: true)
            defer { try? FileManager.default.removeItem(at: unpacked) }
            _ = try Shell.run(URL(fileURLWithPath: "/usr/bin/ditto"), arguments: ["-x", "-k", archive.path, unpacked.path], input: "")
            // The shell is `sqlite3`, at the top of the archive or in a folder named after it.
            let enumerator = FileManager.default.enumerator(at: unpacked, includingPropertiesForKeys: nil)
            guard let found = (enumerator?.allObjects as? [URL])?.first(where: { $0.lastPathComponent == "sqlite3" }) else {
                throw DownloadError(url: binary.url, detail: "no sqlite3 in the archive", missingShell: true)
            }
            try FileManager.default.moveItem(at: found, to: executable)
        }
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)
        return executable
    }

    struct DownloadError: Error, CustomStringConvertible {
        var url: URL
        var detail: String
        /// The archive downloaded but has no `sqlite3` in it.
        var missingShell = false
        var description: String { "\(url): \(detail)" }
    }
}

/// Runs command-line programs.
enum Shell {

    struct Result {
        var outputData: Data
        var errorData: Data
        var output: String { String(decoding: outputData, as: UTF8.self) }
        var error: String { String(decoding: errorData, as: UTF8.self) }
    }

    /// Runs `executable` (by default as `sqlite3 :memory:`) in a temporary folder, feeding it `input`.
    static func run(_ executable: URL, arguments: [String] = [":memory:"], input: String) throws -> Result {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("BinaryAgreementTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        process.currentDirectoryURL = directory   // `VACUUM INTO 'copy.db'` and the like write here
        let stdin = Pipe(), stdout = Pipe(), stderr = Pipe()
        process.standardInput = stdin
        process.standardOutput = stdout
        process.standardError = stderr
        try process.run()

        // Read both pipes while the process runs, so neither fills up and blocks it.
        let collected = Collected()
        let group = DispatchGroup()
        for (pipe, isError) in [(stdout, false), (stderr, true)] {
            group.enter()
            DispatchQueue.global().async {
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                collected.set(data, isError: isError)
                group.leave()
            }
        }
        stdin.fileHandleForWriting.write(Data(input.utf8))
        try stdin.fileHandleForWriting.close()
        process.waitUntilExit()
        group.wait()
        return Result(outputData: collected.output, errorData: collected.error)
    }

    /// What `file` says an executable is built for, e.g. `Mach-O executable i386`.
    static func architecture(of executable: URL) -> String {
        let result = try? run(URL(fileURLWithPath: "/usr/bin/file"), arguments: ["-b", executable.path], input: "")
        return result?.output.trimmingCharacters(in: .whitespacesAndNewlines) ?? "unknown architecture"
    }

    /// `transform` applied to every element, several at a time, results in order.
    static func concurrentMap<T: Sendable, R: Sendable>(_ items: [T], _ transform: @escaping @Sendable (T) -> R) -> [R] {
        let results = Results<R>(count: items.count)
        DispatchQueue.concurrentPerform(iterations: items.count) { index in
            results.set(index, transform(items[index]))
        }
        return results.values
    }

    private final class Collected: @unchecked Sendable {
        private let lock = NSLock()
        private(set) var output = Data()
        private(set) var error = Data()
        func set(_ data: Data, isError: Bool) {
            lock.lock(); defer { lock.unlock() }
            if isError { error = data } else { output = data }
        }
    }

    private final class Results<R>: @unchecked Sendable {
        private let lock = NSLock()
        private var storage: [R?]
        init(count: Int) { storage = Array(repeating: nil, count: count) }
        func set(_ index: Int, _ value: R) { lock.lock(); storage[index] = value; lock.unlock() }
        var values: [R] { lock.lock(); defer { lock.unlock() }; return storage.map { $0! } }
    }
}
