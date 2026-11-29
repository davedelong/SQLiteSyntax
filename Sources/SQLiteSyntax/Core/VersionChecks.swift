// Releases that depend on more than whether a part is present (codegen.json `versionChecks`). The generated
// `build(using:)` of each type here calls its `checkVersions(using:)`, so building checks them and
// `minimumRequiredVersion` reports them.

extension Values {
    /// More than one row, `VALUES (1), (2)`, since SQLite 3.7.11 (parse.y `valuelist`).
    func checkVersions(using builder: inout SyntaxBuilder) throws(SyntaxError) {
        if values.count > 1 { try builder.require(SQLiteVersion(3, 7, 11), for: self) }
    }
}

extension Upsert {
    /// More than one `ON CONFLICT` clause since SQLite 3.35.0 (parse.y `upsert ::= … upsert`).
    func checkVersions(using builder: inout SyntaxBuilder) throws(SyntaxError) {
        if clauses.count > 1 { try builder.require(SQLiteVersion(3, 35, 0), for: self) }
    }
}

extension IndexedColumn {
    /// Indexing an expression since SQLite 3.9.0 (parse.y's `sortlist` replaced `idxlist`, which took only a
    /// column name). A bare column, collated or not, works in every release, whichever case holds it: the parser
    /// reads `a COLLATE NOCASE` as one expression.
    func checkVersions(using builder: inout SyntaxBuilder) throws(SyntaxError) {
        guard case .expression(let expression) = target else { return }
        switch expression {
            case .columnName(nil, nil, _):
                return
            case .collate(.columnName(nil, nil, _), _) where collationName == nil:
                return
            default:
                try builder.require(SQLiteVersion(3, 9, 0), for: self)
        }
    }
}
