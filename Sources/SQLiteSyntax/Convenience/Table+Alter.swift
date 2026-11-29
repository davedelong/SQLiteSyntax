//
//  Table+Alter.swift
//  SQLiteSyntax
//
//  Created by Dave DeLong on 11/29/26.
//

extension AlterTableStatement.Action {
    
    // MARK: Table
    
    public static func rename(_ name: Name<Table>) -> Self {
        .rename(.table(name))
    }
    
    // MARK: Columns
    
    public static func rename(column: Name<Column>, to newName: Name<Column>) -> Self {
        .rename(.column(column: true, columnName: column, newColumnName: newName))
    }
    
    public static func add(column: ColumnDefinition) -> Self {
        .add(.columnDefinition(column: true, columnDefinition: column))
    }
    
    public static func drop(column: Name<Column>) -> Self {
        .drop(.columnName(column: true, columnName: column))
    }
    
    public static func alter(column: Name<Column>, change: Change) -> Self {
        .alter(column: true, columnName: column, change: change)
    }
    
    // MARK: Constraints
    
    public static func add(constraint: Name<Any>? = nil, check: Expression, conflict: Conflict? = nil) -> Self {
        .add(.check(constraintName: constraint, check: check, conflict: conflict))
    }
    
    public static func drop(constraint: Name<Any>) -> Self {
        .drop(.constraint(constraint))
    }
    
}
