import 'package:flutter/foundation.dart';

/// One side of a report: who made it, or who it is for.
@immutable
class ReportParty {
  const ReportParty({required this.name, required this.department});

  /// A person's name, as typed: `Ramzi`.
  final String name;

  /// One of `QaLensConfig.reportDepartments` or any other: `QA`.
  final String department;

  /// `Ramzi · QA`
  String get label => '$name · $department';

  /// The same party without spaces around the name and the department.
  ReportParty get trimmed => ReportParty(name: name.trim(), department: department.trim());

  Map<String, Object?> toJson() => {'name': name, 'department': department};

  /// Null unless [json] has a name and a department that are not blank.
  static ReportParty? fromJson(Object? json) {
    if (json case {'name': final String name, 'department': final String department}
        when name.trim().isNotEmpty && department.trim().isNotEmpty) {
      return ReportParty(name: name, department: department).trimmed;
    }
    return null;
  }

  @override
  bool operator ==(Object other) => other is ReportParty && other.name == name && other.department == department;

  @override
  int get hashCode => Object.hash(name, department);

  @override
  String toString() => label;
}

/// Who a report is from and who it is for, asked before it is made:
/// from Ramzi in QA, to Younes in Backend.
@immutable
class ReportParties {
  const ReportParties({required this.from, required this.to});

  final ReportParty from;
  final ReportParty to;

  Map<String, Object?> toJson() => {'from': from.toJson(), 'to': to.toJson()};

  /// Null unless [json] has a whole From and a whole To.
  static ReportParties? fromJson(Object? json) {
    if (json is! Map) return null;
    final from = ReportParty.fromJson(json['from']);
    final to = ReportParty.fromJson(json['to']);
    return from == null || to == null ? null : ReportParties(from: from, to: to);
  }

  @override
  bool operator ==(Object other) => other is ReportParties && other.from == from && other.to == to;

  @override
  int get hashCode => Object.hash(from, to);

  @override
  String toString() => 'From $from, to $to';
}
