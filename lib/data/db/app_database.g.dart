// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'app_database.dart';

// ignore_for_file: type=lint
class $AppSettingsTable extends AppSettings
    with TableInfo<$AppSettingsTable, AppSetting> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $AppSettingsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _keyMeta = const VerificationMeta('key');
  @override
  late final GeneratedColumn<String> key = GeneratedColumn<String>(
    'key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _valueMeta = const VerificationMeta('value');
  @override
  late final GeneratedColumn<String> value = GeneratedColumn<String>(
    'value',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [key, value, updatedAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'app_settings';
  @override
  VerificationContext validateIntegrity(
    Insertable<AppSetting> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('key')) {
      context.handle(
        _keyMeta,
        key.isAcceptableOrUnknown(data['key']!, _keyMeta),
      );
    } else if (isInserting) {
      context.missing(_keyMeta);
    }
    if (data.containsKey('value')) {
      context.handle(
        _valueMeta,
        value.isAcceptableOrUnknown(data['value']!, _valueMeta),
      );
    } else if (isInserting) {
      context.missing(_valueMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {key};
  @override
  AppSetting map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return AppSetting(
      key: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}key'],
      )!,
      value: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}value'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $AppSettingsTable createAlias(String alias) {
    return $AppSettingsTable(attachedDatabase, alias);
  }
}

class AppSetting extends DataClass implements Insertable<AppSetting> {
  final String key;
  final String value;
  final int updatedAt;
  const AppSetting({
    required this.key,
    required this.value,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['key'] = Variable<String>(key);
    map['value'] = Variable<String>(value);
    map['updated_at'] = Variable<int>(updatedAt);
    return map;
  }

  AppSettingsCompanion toCompanion(bool nullToAbsent) {
    return AppSettingsCompanion(
      key: Value(key),
      value: Value(value),
      updatedAt: Value(updatedAt),
    );
  }

  factory AppSetting.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return AppSetting(
      key: serializer.fromJson<String>(json['key']),
      value: serializer.fromJson<String>(json['value']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'key': serializer.toJson<String>(key),
      'value': serializer.toJson<String>(value),
      'updatedAt': serializer.toJson<int>(updatedAt),
    };
  }

  AppSetting copyWith({String? key, String? value, int? updatedAt}) =>
      AppSetting(
        key: key ?? this.key,
        value: value ?? this.value,
        updatedAt: updatedAt ?? this.updatedAt,
      );
  AppSetting copyWithCompanion(AppSettingsCompanion data) {
    return AppSetting(
      key: data.key.present ? data.key.value : this.key,
      value: data.value.present ? data.value.value : this.value,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('AppSetting(')
          ..write('key: $key, ')
          ..write('value: $value, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(key, value, updatedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is AppSetting &&
          other.key == this.key &&
          other.value == this.value &&
          other.updatedAt == this.updatedAt);
}

class AppSettingsCompanion extends UpdateCompanion<AppSetting> {
  final Value<String> key;
  final Value<String> value;
  final Value<int> updatedAt;
  final Value<int> rowid;
  const AppSettingsCompanion({
    this.key = const Value.absent(),
    this.value = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  AppSettingsCompanion.insert({
    required String key,
    required String value,
    required int updatedAt,
    this.rowid = const Value.absent(),
  }) : key = Value(key),
       value = Value(value),
       updatedAt = Value(updatedAt);
  static Insertable<AppSetting> custom({
    Expression<String>? key,
    Expression<String>? value,
    Expression<int>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (key != null) 'key': key,
      if (value != null) 'value': value,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  AppSettingsCompanion copyWith({
    Value<String>? key,
    Value<String>? value,
    Value<int>? updatedAt,
    Value<int>? rowid,
  }) {
    return AppSettingsCompanion(
      key: key ?? this.key,
      value: value ?? this.value,
      updatedAt: updatedAt ?? this.updatedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (key.present) {
      map['key'] = Variable<String>(key.value);
    }
    if (value.present) {
      map['value'] = Variable<String>(value.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<int>(updatedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('AppSettingsCompanion(')
          ..write('key: $key, ')
          ..write('value: $value, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $SourcesTable extends Sources with TableInfo<$SourcesTable, Source> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SourcesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _sourceKeyMeta = const VerificationMeta(
    'sourceKey',
  );
  @override
  late final GeneratedColumn<String> sourceKey = GeneratedColumn<String>(
    'source_key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _protocolMeta = const VerificationMeta(
    'protocol',
  );
  @override
  late final GeneratedColumn<String> protocol = GeneratedColumn<String>(
    'protocol',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant<String>('maccms'),
  );
  static const VerificationMeta _apiUrlMeta = const VerificationMeta('apiUrl');
  @override
  late final GeneratedColumn<String> apiUrl = GeneratedColumn<String>(
    'api_url',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _detailUrlMeta = const VerificationMeta(
    'detailUrl',
  );
  @override
  late final GeneratedColumn<String> detailUrl = GeneratedColumn<String>(
    'detail_url',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant<String>(''),
  );
  static const VerificationMeta _rulesJsonMeta = const VerificationMeta(
    'rulesJson',
  );
  @override
  late final GeneratedColumn<String> rulesJson = GeneratedColumn<String>(
    'rules_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant<String>(''),
  );
  static const VerificationMeta _isAdultMeta = const VerificationMeta(
    'isAdult',
  );
  @override
  late final GeneratedColumn<bool> isAdult = GeneratedColumn<bool>(
    'is_adult',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("is_adult" IN (0, 1))',
    ),
    defaultValue: const Constant<bool>(false),
  );
  static const VerificationMeta _enabledMeta = const VerificationMeta(
    'enabled',
  );
  @override
  late final GeneratedColumn<bool> enabled = GeneratedColumn<bool>(
    'enabled',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("enabled" IN (0, 1))',
    ),
    defaultValue: const Constant<bool>(true),
  );
  static const VerificationMeta _priorityMeta = const VerificationMeta(
    'priority',
  );
  @override
  late final GeneratedColumn<int> priority = GeneratedColumn<int>(
    'priority',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant<int>(100),
  );
  static const VerificationMeta _lastStatusMeta = const VerificationMeta(
    'lastStatus',
  );
  @override
  late final GeneratedColumn<String> lastStatus = GeneratedColumn<String>(
    'last_status',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant<String>(''),
  );
  static const VerificationMeta _lastLatencyMsMeta = const VerificationMeta(
    'lastLatencyMs',
  );
  @override
  late final GeneratedColumn<int> lastLatencyMs = GeneratedColumn<int>(
    'last_latency_ms',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _lastErrorMeta = const VerificationMeta(
    'lastError',
  );
  @override
  late final GeneratedColumn<String> lastError = GeneratedColumn<String>(
    'last_error',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant<String>(''),
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    sourceKey,
    name,
    protocol,
    apiUrl,
    detailUrl,
    rulesJson,
    isAdult,
    enabled,
    priority,
    lastStatus,
    lastLatencyMs,
    lastError,
    updatedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'sources';
  @override
  VerificationContext validateIntegrity(
    Insertable<Source> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('source_key')) {
      context.handle(
        _sourceKeyMeta,
        sourceKey.isAcceptableOrUnknown(data['source_key']!, _sourceKeyMeta),
      );
    } else if (isInserting) {
      context.missing(_sourceKeyMeta);
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('protocol')) {
      context.handle(
        _protocolMeta,
        protocol.isAcceptableOrUnknown(data['protocol']!, _protocolMeta),
      );
    }
    if (data.containsKey('api_url')) {
      context.handle(
        _apiUrlMeta,
        apiUrl.isAcceptableOrUnknown(data['api_url']!, _apiUrlMeta),
      );
    } else if (isInserting) {
      context.missing(_apiUrlMeta);
    }
    if (data.containsKey('detail_url')) {
      context.handle(
        _detailUrlMeta,
        detailUrl.isAcceptableOrUnknown(data['detail_url']!, _detailUrlMeta),
      );
    }
    if (data.containsKey('rules_json')) {
      context.handle(
        _rulesJsonMeta,
        rulesJson.isAcceptableOrUnknown(data['rules_json']!, _rulesJsonMeta),
      );
    }
    if (data.containsKey('is_adult')) {
      context.handle(
        _isAdultMeta,
        isAdult.isAcceptableOrUnknown(data['is_adult']!, _isAdultMeta),
      );
    }
    if (data.containsKey('enabled')) {
      context.handle(
        _enabledMeta,
        enabled.isAcceptableOrUnknown(data['enabled']!, _enabledMeta),
      );
    }
    if (data.containsKey('priority')) {
      context.handle(
        _priorityMeta,
        priority.isAcceptableOrUnknown(data['priority']!, _priorityMeta),
      );
    }
    if (data.containsKey('last_status')) {
      context.handle(
        _lastStatusMeta,
        lastStatus.isAcceptableOrUnknown(data['last_status']!, _lastStatusMeta),
      );
    }
    if (data.containsKey('last_latency_ms')) {
      context.handle(
        _lastLatencyMsMeta,
        lastLatencyMs.isAcceptableOrUnknown(
          data['last_latency_ms']!,
          _lastLatencyMsMeta,
        ),
      );
    }
    if (data.containsKey('last_error')) {
      context.handle(
        _lastErrorMeta,
        lastError.isAcceptableOrUnknown(data['last_error']!, _lastErrorMeta),
      );
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {sourceKey};
  @override
  Source map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return Source(
      sourceKey: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}source_key'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      protocol: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}protocol'],
      )!,
      apiUrl: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}api_url'],
      )!,
      detailUrl: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}detail_url'],
      )!,
      rulesJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}rules_json'],
      )!,
      isAdult: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_adult'],
      )!,
      enabled: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}enabled'],
      )!,
      priority: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}priority'],
      )!,
      lastStatus: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}last_status'],
      )!,
      lastLatencyMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}last_latency_ms'],
      ),
      lastError: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}last_error'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $SourcesTable createAlias(String alias) {
    return $SourcesTable(attachedDatabase, alias);
  }
}

class Source extends DataClass implements Insertable<Source> {
  final String sourceKey;
  final String name;
  final String protocol;
  final String apiUrl;
  final String detailUrl;
  final String rulesJson;
  final bool isAdult;
  final bool enabled;
  final int priority;
  final String lastStatus;
  final int? lastLatencyMs;
  final String lastError;
  final int updatedAt;
  const Source({
    required this.sourceKey,
    required this.name,
    required this.protocol,
    required this.apiUrl,
    required this.detailUrl,
    required this.rulesJson,
    required this.isAdult,
    required this.enabled,
    required this.priority,
    required this.lastStatus,
    this.lastLatencyMs,
    required this.lastError,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['source_key'] = Variable<String>(sourceKey);
    map['name'] = Variable<String>(name);
    map['protocol'] = Variable<String>(protocol);
    map['api_url'] = Variable<String>(apiUrl);
    map['detail_url'] = Variable<String>(detailUrl);
    map['rules_json'] = Variable<String>(rulesJson);
    map['is_adult'] = Variable<bool>(isAdult);
    map['enabled'] = Variable<bool>(enabled);
    map['priority'] = Variable<int>(priority);
    map['last_status'] = Variable<String>(lastStatus);
    if (!nullToAbsent || lastLatencyMs != null) {
      map['last_latency_ms'] = Variable<int>(lastLatencyMs);
    }
    map['last_error'] = Variable<String>(lastError);
    map['updated_at'] = Variable<int>(updatedAt);
    return map;
  }

  SourcesCompanion toCompanion(bool nullToAbsent) {
    return SourcesCompanion(
      sourceKey: Value(sourceKey),
      name: Value(name),
      protocol: Value(protocol),
      apiUrl: Value(apiUrl),
      detailUrl: Value(detailUrl),
      rulesJson: Value(rulesJson),
      isAdult: Value(isAdult),
      enabled: Value(enabled),
      priority: Value(priority),
      lastStatus: Value(lastStatus),
      lastLatencyMs: lastLatencyMs == null && nullToAbsent
          ? const Value.absent()
          : Value(lastLatencyMs),
      lastError: Value(lastError),
      updatedAt: Value(updatedAt),
    );
  }

  factory Source.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return Source(
      sourceKey: serializer.fromJson<String>(json['sourceKey']),
      name: serializer.fromJson<String>(json['name']),
      protocol: serializer.fromJson<String>(json['protocol']),
      apiUrl: serializer.fromJson<String>(json['apiUrl']),
      detailUrl: serializer.fromJson<String>(json['detailUrl']),
      rulesJson: serializer.fromJson<String>(json['rulesJson']),
      isAdult: serializer.fromJson<bool>(json['isAdult']),
      enabled: serializer.fromJson<bool>(json['enabled']),
      priority: serializer.fromJson<int>(json['priority']),
      lastStatus: serializer.fromJson<String>(json['lastStatus']),
      lastLatencyMs: serializer.fromJson<int?>(json['lastLatencyMs']),
      lastError: serializer.fromJson<String>(json['lastError']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'sourceKey': serializer.toJson<String>(sourceKey),
      'name': serializer.toJson<String>(name),
      'protocol': serializer.toJson<String>(protocol),
      'apiUrl': serializer.toJson<String>(apiUrl),
      'detailUrl': serializer.toJson<String>(detailUrl),
      'rulesJson': serializer.toJson<String>(rulesJson),
      'isAdult': serializer.toJson<bool>(isAdult),
      'enabled': serializer.toJson<bool>(enabled),
      'priority': serializer.toJson<int>(priority),
      'lastStatus': serializer.toJson<String>(lastStatus),
      'lastLatencyMs': serializer.toJson<int?>(lastLatencyMs),
      'lastError': serializer.toJson<String>(lastError),
      'updatedAt': serializer.toJson<int>(updatedAt),
    };
  }

  Source copyWith({
    String? sourceKey,
    String? name,
    String? protocol,
    String? apiUrl,
    String? detailUrl,
    String? rulesJson,
    bool? isAdult,
    bool? enabled,
    int? priority,
    String? lastStatus,
    Value<int?> lastLatencyMs = const Value.absent(),
    String? lastError,
    int? updatedAt,
  }) => Source(
    sourceKey: sourceKey ?? this.sourceKey,
    name: name ?? this.name,
    protocol: protocol ?? this.protocol,
    apiUrl: apiUrl ?? this.apiUrl,
    detailUrl: detailUrl ?? this.detailUrl,
    rulesJson: rulesJson ?? this.rulesJson,
    isAdult: isAdult ?? this.isAdult,
    enabled: enabled ?? this.enabled,
    priority: priority ?? this.priority,
    lastStatus: lastStatus ?? this.lastStatus,
    lastLatencyMs: lastLatencyMs.present
        ? lastLatencyMs.value
        : this.lastLatencyMs,
    lastError: lastError ?? this.lastError,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  Source copyWithCompanion(SourcesCompanion data) {
    return Source(
      sourceKey: data.sourceKey.present ? data.sourceKey.value : this.sourceKey,
      name: data.name.present ? data.name.value : this.name,
      protocol: data.protocol.present ? data.protocol.value : this.protocol,
      apiUrl: data.apiUrl.present ? data.apiUrl.value : this.apiUrl,
      detailUrl: data.detailUrl.present ? data.detailUrl.value : this.detailUrl,
      rulesJson: data.rulesJson.present ? data.rulesJson.value : this.rulesJson,
      isAdult: data.isAdult.present ? data.isAdult.value : this.isAdult,
      enabled: data.enabled.present ? data.enabled.value : this.enabled,
      priority: data.priority.present ? data.priority.value : this.priority,
      lastStatus: data.lastStatus.present
          ? data.lastStatus.value
          : this.lastStatus,
      lastLatencyMs: data.lastLatencyMs.present
          ? data.lastLatencyMs.value
          : this.lastLatencyMs,
      lastError: data.lastError.present ? data.lastError.value : this.lastError,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('Source(')
          ..write('sourceKey: $sourceKey, ')
          ..write('name: $name, ')
          ..write('protocol: $protocol, ')
          ..write('apiUrl: $apiUrl, ')
          ..write('detailUrl: $detailUrl, ')
          ..write('rulesJson: $rulesJson, ')
          ..write('isAdult: $isAdult, ')
          ..write('enabled: $enabled, ')
          ..write('priority: $priority, ')
          ..write('lastStatus: $lastStatus, ')
          ..write('lastLatencyMs: $lastLatencyMs, ')
          ..write('lastError: $lastError, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    sourceKey,
    name,
    protocol,
    apiUrl,
    detailUrl,
    rulesJson,
    isAdult,
    enabled,
    priority,
    lastStatus,
    lastLatencyMs,
    lastError,
    updatedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Source &&
          other.sourceKey == this.sourceKey &&
          other.name == this.name &&
          other.protocol == this.protocol &&
          other.apiUrl == this.apiUrl &&
          other.detailUrl == this.detailUrl &&
          other.rulesJson == this.rulesJson &&
          other.isAdult == this.isAdult &&
          other.enabled == this.enabled &&
          other.priority == this.priority &&
          other.lastStatus == this.lastStatus &&
          other.lastLatencyMs == this.lastLatencyMs &&
          other.lastError == this.lastError &&
          other.updatedAt == this.updatedAt);
}

class SourcesCompanion extends UpdateCompanion<Source> {
  final Value<String> sourceKey;
  final Value<String> name;
  final Value<String> protocol;
  final Value<String> apiUrl;
  final Value<String> detailUrl;
  final Value<String> rulesJson;
  final Value<bool> isAdult;
  final Value<bool> enabled;
  final Value<int> priority;
  final Value<String> lastStatus;
  final Value<int?> lastLatencyMs;
  final Value<String> lastError;
  final Value<int> updatedAt;
  final Value<int> rowid;
  const SourcesCompanion({
    this.sourceKey = const Value.absent(),
    this.name = const Value.absent(),
    this.protocol = const Value.absent(),
    this.apiUrl = const Value.absent(),
    this.detailUrl = const Value.absent(),
    this.rulesJson = const Value.absent(),
    this.isAdult = const Value.absent(),
    this.enabled = const Value.absent(),
    this.priority = const Value.absent(),
    this.lastStatus = const Value.absent(),
    this.lastLatencyMs = const Value.absent(),
    this.lastError = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  SourcesCompanion.insert({
    required String sourceKey,
    required String name,
    this.protocol = const Value.absent(),
    required String apiUrl,
    this.detailUrl = const Value.absent(),
    this.rulesJson = const Value.absent(),
    this.isAdult = const Value.absent(),
    this.enabled = const Value.absent(),
    this.priority = const Value.absent(),
    this.lastStatus = const Value.absent(),
    this.lastLatencyMs = const Value.absent(),
    this.lastError = const Value.absent(),
    required int updatedAt,
    this.rowid = const Value.absent(),
  }) : sourceKey = Value(sourceKey),
       name = Value(name),
       apiUrl = Value(apiUrl),
       updatedAt = Value(updatedAt);
  static Insertable<Source> custom({
    Expression<String>? sourceKey,
    Expression<String>? name,
    Expression<String>? protocol,
    Expression<String>? apiUrl,
    Expression<String>? detailUrl,
    Expression<String>? rulesJson,
    Expression<bool>? isAdult,
    Expression<bool>? enabled,
    Expression<int>? priority,
    Expression<String>? lastStatus,
    Expression<int>? lastLatencyMs,
    Expression<String>? lastError,
    Expression<int>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (sourceKey != null) 'source_key': sourceKey,
      if (name != null) 'name': name,
      if (protocol != null) 'protocol': protocol,
      if (apiUrl != null) 'api_url': apiUrl,
      if (detailUrl != null) 'detail_url': detailUrl,
      if (rulesJson != null) 'rules_json': rulesJson,
      if (isAdult != null) 'is_adult': isAdult,
      if (enabled != null) 'enabled': enabled,
      if (priority != null) 'priority': priority,
      if (lastStatus != null) 'last_status': lastStatus,
      if (lastLatencyMs != null) 'last_latency_ms': lastLatencyMs,
      if (lastError != null) 'last_error': lastError,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  SourcesCompanion copyWith({
    Value<String>? sourceKey,
    Value<String>? name,
    Value<String>? protocol,
    Value<String>? apiUrl,
    Value<String>? detailUrl,
    Value<String>? rulesJson,
    Value<bool>? isAdult,
    Value<bool>? enabled,
    Value<int>? priority,
    Value<String>? lastStatus,
    Value<int?>? lastLatencyMs,
    Value<String>? lastError,
    Value<int>? updatedAt,
    Value<int>? rowid,
  }) {
    return SourcesCompanion(
      sourceKey: sourceKey ?? this.sourceKey,
      name: name ?? this.name,
      protocol: protocol ?? this.protocol,
      apiUrl: apiUrl ?? this.apiUrl,
      detailUrl: detailUrl ?? this.detailUrl,
      rulesJson: rulesJson ?? this.rulesJson,
      isAdult: isAdult ?? this.isAdult,
      enabled: enabled ?? this.enabled,
      priority: priority ?? this.priority,
      lastStatus: lastStatus ?? this.lastStatus,
      lastLatencyMs: lastLatencyMs ?? this.lastLatencyMs,
      lastError: lastError ?? this.lastError,
      updatedAt: updatedAt ?? this.updatedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (sourceKey.present) {
      map['source_key'] = Variable<String>(sourceKey.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (protocol.present) {
      map['protocol'] = Variable<String>(protocol.value);
    }
    if (apiUrl.present) {
      map['api_url'] = Variable<String>(apiUrl.value);
    }
    if (detailUrl.present) {
      map['detail_url'] = Variable<String>(detailUrl.value);
    }
    if (rulesJson.present) {
      map['rules_json'] = Variable<String>(rulesJson.value);
    }
    if (isAdult.present) {
      map['is_adult'] = Variable<bool>(isAdult.value);
    }
    if (enabled.present) {
      map['enabled'] = Variable<bool>(enabled.value);
    }
    if (priority.present) {
      map['priority'] = Variable<int>(priority.value);
    }
    if (lastStatus.present) {
      map['last_status'] = Variable<String>(lastStatus.value);
    }
    if (lastLatencyMs.present) {
      map['last_latency_ms'] = Variable<int>(lastLatencyMs.value);
    }
    if (lastError.present) {
      map['last_error'] = Variable<String>(lastError.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<int>(updatedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SourcesCompanion(')
          ..write('sourceKey: $sourceKey, ')
          ..write('name: $name, ')
          ..write('protocol: $protocol, ')
          ..write('apiUrl: $apiUrl, ')
          ..write('detailUrl: $detailUrl, ')
          ..write('rulesJson: $rulesJson, ')
          ..write('isAdult: $isAdult, ')
          ..write('enabled: $enabled, ')
          ..write('priority: $priority, ')
          ..write('lastStatus: $lastStatus, ')
          ..write('lastLatencyMs: $lastLatencyMs, ')
          ..write('lastError: $lastError, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $FavoritesTable extends Favorites
    with TableInfo<$FavoritesTable, Favorite> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $FavoritesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _itemKeyMeta = const VerificationMeta(
    'itemKey',
  );
  @override
  late final GeneratedColumn<String> itemKey = GeneratedColumn<String>(
    'item_key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _channelMeta = const VerificationMeta(
    'channel',
  );
  @override
  late final GeneratedColumn<String> channel = GeneratedColumn<String>(
    'channel',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant<String>('cinema'),
  );
  static const VerificationMeta _sourceKeyMeta = const VerificationMeta(
    'sourceKey',
  );
  @override
  late final GeneratedColumn<String> sourceKey = GeneratedColumn<String>(
    'source_key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _vodIdMeta = const VerificationMeta('vodId');
  @override
  late final GeneratedColumn<String> vodId = GeneratedColumn<String>(
    'vod_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _titleMeta = const VerificationMeta('title');
  @override
  late final GeneratedColumn<String> title = GeneratedColumn<String>(
    'title',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _coverUrlMeta = const VerificationMeta(
    'coverUrl',
  );
  @override
  late final GeneratedColumn<String> coverUrl = GeneratedColumn<String>(
    'cover_url',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant<String>(''),
  );
  static const VerificationMeta _statusMeta = const VerificationMeta('status');
  @override
  late final GeneratedColumn<String> status = GeneratedColumn<String>(
    'status',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant<String>('WATCHING'),
  );
  static const VerificationMeta _metaJsonMeta = const VerificationMeta(
    'metaJson',
  );
  @override
  late final GeneratedColumn<String> metaJson = GeneratedColumn<String>(
    'meta_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant<String>('{}'),
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    itemKey,
    channel,
    sourceKey,
    vodId,
    title,
    coverUrl,
    status,
    metaJson,
    updatedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'favorites';
  @override
  VerificationContext validateIntegrity(
    Insertable<Favorite> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('item_key')) {
      context.handle(
        _itemKeyMeta,
        itemKey.isAcceptableOrUnknown(data['item_key']!, _itemKeyMeta),
      );
    } else if (isInserting) {
      context.missing(_itemKeyMeta);
    }
    if (data.containsKey('channel')) {
      context.handle(
        _channelMeta,
        channel.isAcceptableOrUnknown(data['channel']!, _channelMeta),
      );
    }
    if (data.containsKey('source_key')) {
      context.handle(
        _sourceKeyMeta,
        sourceKey.isAcceptableOrUnknown(data['source_key']!, _sourceKeyMeta),
      );
    } else if (isInserting) {
      context.missing(_sourceKeyMeta);
    }
    if (data.containsKey('vod_id')) {
      context.handle(
        _vodIdMeta,
        vodId.isAcceptableOrUnknown(data['vod_id']!, _vodIdMeta),
      );
    } else if (isInserting) {
      context.missing(_vodIdMeta);
    }
    if (data.containsKey('title')) {
      context.handle(
        _titleMeta,
        title.isAcceptableOrUnknown(data['title']!, _titleMeta),
      );
    } else if (isInserting) {
      context.missing(_titleMeta);
    }
    if (data.containsKey('cover_url')) {
      context.handle(
        _coverUrlMeta,
        coverUrl.isAcceptableOrUnknown(data['cover_url']!, _coverUrlMeta),
      );
    }
    if (data.containsKey('status')) {
      context.handle(
        _statusMeta,
        status.isAcceptableOrUnknown(data['status']!, _statusMeta),
      );
    }
    if (data.containsKey('meta_json')) {
      context.handle(
        _metaJsonMeta,
        metaJson.isAcceptableOrUnknown(data['meta_json']!, _metaJsonMeta),
      );
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {itemKey};
  @override
  Favorite map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return Favorite(
      itemKey: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}item_key'],
      )!,
      channel: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}channel'],
      )!,
      sourceKey: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}source_key'],
      )!,
      vodId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}vod_id'],
      )!,
      title: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title'],
      )!,
      coverUrl: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}cover_url'],
      )!,
      status: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}status'],
      )!,
      metaJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}meta_json'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $FavoritesTable createAlias(String alias) {
    return $FavoritesTable(attachedDatabase, alias);
  }
}

class Favorite extends DataClass implements Insertable<Favorite> {
  final String itemKey;
  final String channel;
  final String sourceKey;
  final String vodId;
  final String title;
  final String coverUrl;
  final String status;
  final String metaJson;
  final int updatedAt;
  const Favorite({
    required this.itemKey,
    required this.channel,
    required this.sourceKey,
    required this.vodId,
    required this.title,
    required this.coverUrl,
    required this.status,
    required this.metaJson,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['item_key'] = Variable<String>(itemKey);
    map['channel'] = Variable<String>(channel);
    map['source_key'] = Variable<String>(sourceKey);
    map['vod_id'] = Variable<String>(vodId);
    map['title'] = Variable<String>(title);
    map['cover_url'] = Variable<String>(coverUrl);
    map['status'] = Variable<String>(status);
    map['meta_json'] = Variable<String>(metaJson);
    map['updated_at'] = Variable<int>(updatedAt);
    return map;
  }

  FavoritesCompanion toCompanion(bool nullToAbsent) {
    return FavoritesCompanion(
      itemKey: Value(itemKey),
      channel: Value(channel),
      sourceKey: Value(sourceKey),
      vodId: Value(vodId),
      title: Value(title),
      coverUrl: Value(coverUrl),
      status: Value(status),
      metaJson: Value(metaJson),
      updatedAt: Value(updatedAt),
    );
  }

  factory Favorite.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return Favorite(
      itemKey: serializer.fromJson<String>(json['itemKey']),
      channel: serializer.fromJson<String>(json['channel']),
      sourceKey: serializer.fromJson<String>(json['sourceKey']),
      vodId: serializer.fromJson<String>(json['vodId']),
      title: serializer.fromJson<String>(json['title']),
      coverUrl: serializer.fromJson<String>(json['coverUrl']),
      status: serializer.fromJson<String>(json['status']),
      metaJson: serializer.fromJson<String>(json['metaJson']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'itemKey': serializer.toJson<String>(itemKey),
      'channel': serializer.toJson<String>(channel),
      'sourceKey': serializer.toJson<String>(sourceKey),
      'vodId': serializer.toJson<String>(vodId),
      'title': serializer.toJson<String>(title),
      'coverUrl': serializer.toJson<String>(coverUrl),
      'status': serializer.toJson<String>(status),
      'metaJson': serializer.toJson<String>(metaJson),
      'updatedAt': serializer.toJson<int>(updatedAt),
    };
  }

  Favorite copyWith({
    String? itemKey,
    String? channel,
    String? sourceKey,
    String? vodId,
    String? title,
    String? coverUrl,
    String? status,
    String? metaJson,
    int? updatedAt,
  }) => Favorite(
    itemKey: itemKey ?? this.itemKey,
    channel: channel ?? this.channel,
    sourceKey: sourceKey ?? this.sourceKey,
    vodId: vodId ?? this.vodId,
    title: title ?? this.title,
    coverUrl: coverUrl ?? this.coverUrl,
    status: status ?? this.status,
    metaJson: metaJson ?? this.metaJson,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  Favorite copyWithCompanion(FavoritesCompanion data) {
    return Favorite(
      itemKey: data.itemKey.present ? data.itemKey.value : this.itemKey,
      channel: data.channel.present ? data.channel.value : this.channel,
      sourceKey: data.sourceKey.present ? data.sourceKey.value : this.sourceKey,
      vodId: data.vodId.present ? data.vodId.value : this.vodId,
      title: data.title.present ? data.title.value : this.title,
      coverUrl: data.coverUrl.present ? data.coverUrl.value : this.coverUrl,
      status: data.status.present ? data.status.value : this.status,
      metaJson: data.metaJson.present ? data.metaJson.value : this.metaJson,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('Favorite(')
          ..write('itemKey: $itemKey, ')
          ..write('channel: $channel, ')
          ..write('sourceKey: $sourceKey, ')
          ..write('vodId: $vodId, ')
          ..write('title: $title, ')
          ..write('coverUrl: $coverUrl, ')
          ..write('status: $status, ')
          ..write('metaJson: $metaJson, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    itemKey,
    channel,
    sourceKey,
    vodId,
    title,
    coverUrl,
    status,
    metaJson,
    updatedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Favorite &&
          other.itemKey == this.itemKey &&
          other.channel == this.channel &&
          other.sourceKey == this.sourceKey &&
          other.vodId == this.vodId &&
          other.title == this.title &&
          other.coverUrl == this.coverUrl &&
          other.status == this.status &&
          other.metaJson == this.metaJson &&
          other.updatedAt == this.updatedAt);
}

class FavoritesCompanion extends UpdateCompanion<Favorite> {
  final Value<String> itemKey;
  final Value<String> channel;
  final Value<String> sourceKey;
  final Value<String> vodId;
  final Value<String> title;
  final Value<String> coverUrl;
  final Value<String> status;
  final Value<String> metaJson;
  final Value<int> updatedAt;
  final Value<int> rowid;
  const FavoritesCompanion({
    this.itemKey = const Value.absent(),
    this.channel = const Value.absent(),
    this.sourceKey = const Value.absent(),
    this.vodId = const Value.absent(),
    this.title = const Value.absent(),
    this.coverUrl = const Value.absent(),
    this.status = const Value.absent(),
    this.metaJson = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  FavoritesCompanion.insert({
    required String itemKey,
    this.channel = const Value.absent(),
    required String sourceKey,
    required String vodId,
    required String title,
    this.coverUrl = const Value.absent(),
    this.status = const Value.absent(),
    this.metaJson = const Value.absent(),
    required int updatedAt,
    this.rowid = const Value.absent(),
  }) : itemKey = Value(itemKey),
       sourceKey = Value(sourceKey),
       vodId = Value(vodId),
       title = Value(title),
       updatedAt = Value(updatedAt);
  static Insertable<Favorite> custom({
    Expression<String>? itemKey,
    Expression<String>? channel,
    Expression<String>? sourceKey,
    Expression<String>? vodId,
    Expression<String>? title,
    Expression<String>? coverUrl,
    Expression<String>? status,
    Expression<String>? metaJson,
    Expression<int>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (itemKey != null) 'item_key': itemKey,
      if (channel != null) 'channel': channel,
      if (sourceKey != null) 'source_key': sourceKey,
      if (vodId != null) 'vod_id': vodId,
      if (title != null) 'title': title,
      if (coverUrl != null) 'cover_url': coverUrl,
      if (status != null) 'status': status,
      if (metaJson != null) 'meta_json': metaJson,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  FavoritesCompanion copyWith({
    Value<String>? itemKey,
    Value<String>? channel,
    Value<String>? sourceKey,
    Value<String>? vodId,
    Value<String>? title,
    Value<String>? coverUrl,
    Value<String>? status,
    Value<String>? metaJson,
    Value<int>? updatedAt,
    Value<int>? rowid,
  }) {
    return FavoritesCompanion(
      itemKey: itemKey ?? this.itemKey,
      channel: channel ?? this.channel,
      sourceKey: sourceKey ?? this.sourceKey,
      vodId: vodId ?? this.vodId,
      title: title ?? this.title,
      coverUrl: coverUrl ?? this.coverUrl,
      status: status ?? this.status,
      metaJson: metaJson ?? this.metaJson,
      updatedAt: updatedAt ?? this.updatedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (itemKey.present) {
      map['item_key'] = Variable<String>(itemKey.value);
    }
    if (channel.present) {
      map['channel'] = Variable<String>(channel.value);
    }
    if (sourceKey.present) {
      map['source_key'] = Variable<String>(sourceKey.value);
    }
    if (vodId.present) {
      map['vod_id'] = Variable<String>(vodId.value);
    }
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (coverUrl.present) {
      map['cover_url'] = Variable<String>(coverUrl.value);
    }
    if (status.present) {
      map['status'] = Variable<String>(status.value);
    }
    if (metaJson.present) {
      map['meta_json'] = Variable<String>(metaJson.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<int>(updatedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('FavoritesCompanion(')
          ..write('itemKey: $itemKey, ')
          ..write('channel: $channel, ')
          ..write('sourceKey: $sourceKey, ')
          ..write('vodId: $vodId, ')
          ..write('title: $title, ')
          ..write('coverUrl: $coverUrl, ')
          ..write('status: $status, ')
          ..write('metaJson: $metaJson, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $WatchProgressTable extends WatchProgress
    with TableInfo<$WatchProgressTable, WatchProgressData> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $WatchProgressTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _itemKeyMeta = const VerificationMeta(
    'itemKey',
  );
  @override
  late final GeneratedColumn<String> itemKey = GeneratedColumn<String>(
    'item_key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _sourceKeyMeta = const VerificationMeta(
    'sourceKey',
  );
  @override
  late final GeneratedColumn<String> sourceKey = GeneratedColumn<String>(
    'source_key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _vodIdMeta = const VerificationMeta('vodId');
  @override
  late final GeneratedColumn<String> vodId = GeneratedColumn<String>(
    'vod_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _titleMeta = const VerificationMeta('title');
  @override
  late final GeneratedColumn<String> title = GeneratedColumn<String>(
    'title',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _coverUrlMeta = const VerificationMeta(
    'coverUrl',
  );
  @override
  late final GeneratedColumn<String> coverUrl = GeneratedColumn<String>(
    'cover_url',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant<String>(''),
  );
  static const VerificationMeta _lineIndexMeta = const VerificationMeta(
    'lineIndex',
  );
  @override
  late final GeneratedColumn<int> lineIndex = GeneratedColumn<int>(
    'line_index',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant<int>(0),
  );
  static const VerificationMeta _episodeOrdinalMeta = const VerificationMeta(
    'episodeOrdinal',
  );
  @override
  late final GeneratedColumn<int> episodeOrdinal = GeneratedColumn<int>(
    'episode_ordinal',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant<int>(1),
  );
  static const VerificationMeta _episodeLabelMeta = const VerificationMeta(
    'episodeLabel',
  );
  @override
  late final GeneratedColumn<String> episodeLabel = GeneratedColumn<String>(
    'episode_label',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant<String>(''),
  );
  static const VerificationMeta _positionMsMeta = const VerificationMeta(
    'positionMs',
  );
  @override
  late final GeneratedColumn<int> positionMs = GeneratedColumn<int>(
    'position_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant<int>(0),
  );
  static const VerificationMeta _durationMsMeta = const VerificationMeta(
    'durationMs',
  );
  @override
  late final GeneratedColumn<int> durationMs = GeneratedColumn<int>(
    'duration_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant<int>(0),
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    itemKey,
    sourceKey,
    vodId,
    title,
    coverUrl,
    lineIndex,
    episodeOrdinal,
    episodeLabel,
    positionMs,
    durationMs,
    updatedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'watch_progress';
  @override
  VerificationContext validateIntegrity(
    Insertable<WatchProgressData> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('item_key')) {
      context.handle(
        _itemKeyMeta,
        itemKey.isAcceptableOrUnknown(data['item_key']!, _itemKeyMeta),
      );
    } else if (isInserting) {
      context.missing(_itemKeyMeta);
    }
    if (data.containsKey('source_key')) {
      context.handle(
        _sourceKeyMeta,
        sourceKey.isAcceptableOrUnknown(data['source_key']!, _sourceKeyMeta),
      );
    } else if (isInserting) {
      context.missing(_sourceKeyMeta);
    }
    if (data.containsKey('vod_id')) {
      context.handle(
        _vodIdMeta,
        vodId.isAcceptableOrUnknown(data['vod_id']!, _vodIdMeta),
      );
    } else if (isInserting) {
      context.missing(_vodIdMeta);
    }
    if (data.containsKey('title')) {
      context.handle(
        _titleMeta,
        title.isAcceptableOrUnknown(data['title']!, _titleMeta),
      );
    } else if (isInserting) {
      context.missing(_titleMeta);
    }
    if (data.containsKey('cover_url')) {
      context.handle(
        _coverUrlMeta,
        coverUrl.isAcceptableOrUnknown(data['cover_url']!, _coverUrlMeta),
      );
    }
    if (data.containsKey('line_index')) {
      context.handle(
        _lineIndexMeta,
        lineIndex.isAcceptableOrUnknown(data['line_index']!, _lineIndexMeta),
      );
    }
    if (data.containsKey('episode_ordinal')) {
      context.handle(
        _episodeOrdinalMeta,
        episodeOrdinal.isAcceptableOrUnknown(
          data['episode_ordinal']!,
          _episodeOrdinalMeta,
        ),
      );
    }
    if (data.containsKey('episode_label')) {
      context.handle(
        _episodeLabelMeta,
        episodeLabel.isAcceptableOrUnknown(
          data['episode_label']!,
          _episodeLabelMeta,
        ),
      );
    }
    if (data.containsKey('position_ms')) {
      context.handle(
        _positionMsMeta,
        positionMs.isAcceptableOrUnknown(data['position_ms']!, _positionMsMeta),
      );
    }
    if (data.containsKey('duration_ms')) {
      context.handle(
        _durationMsMeta,
        durationMs.isAcceptableOrUnknown(data['duration_ms']!, _durationMsMeta),
      );
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {itemKey};
  @override
  WatchProgressData map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return WatchProgressData(
      itemKey: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}item_key'],
      )!,
      sourceKey: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}source_key'],
      )!,
      vodId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}vod_id'],
      )!,
      title: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title'],
      )!,
      coverUrl: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}cover_url'],
      )!,
      lineIndex: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}line_index'],
      )!,
      episodeOrdinal: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}episode_ordinal'],
      )!,
      episodeLabel: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}episode_label'],
      )!,
      positionMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}position_ms'],
      )!,
      durationMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}duration_ms'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $WatchProgressTable createAlias(String alias) {
    return $WatchProgressTable(attachedDatabase, alias);
  }
}

class WatchProgressData extends DataClass
    implements Insertable<WatchProgressData> {
  final String itemKey;
  final String sourceKey;
  final String vodId;
  final String title;
  final String coverUrl;
  final int lineIndex;
  final int episodeOrdinal;
  final String episodeLabel;
  final int positionMs;
  final int durationMs;
  final int updatedAt;
  const WatchProgressData({
    required this.itemKey,
    required this.sourceKey,
    required this.vodId,
    required this.title,
    required this.coverUrl,
    required this.lineIndex,
    required this.episodeOrdinal,
    required this.episodeLabel,
    required this.positionMs,
    required this.durationMs,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['item_key'] = Variable<String>(itemKey);
    map['source_key'] = Variable<String>(sourceKey);
    map['vod_id'] = Variable<String>(vodId);
    map['title'] = Variable<String>(title);
    map['cover_url'] = Variable<String>(coverUrl);
    map['line_index'] = Variable<int>(lineIndex);
    map['episode_ordinal'] = Variable<int>(episodeOrdinal);
    map['episode_label'] = Variable<String>(episodeLabel);
    map['position_ms'] = Variable<int>(positionMs);
    map['duration_ms'] = Variable<int>(durationMs);
    map['updated_at'] = Variable<int>(updatedAt);
    return map;
  }

  WatchProgressCompanion toCompanion(bool nullToAbsent) {
    return WatchProgressCompanion(
      itemKey: Value(itemKey),
      sourceKey: Value(sourceKey),
      vodId: Value(vodId),
      title: Value(title),
      coverUrl: Value(coverUrl),
      lineIndex: Value(lineIndex),
      episodeOrdinal: Value(episodeOrdinal),
      episodeLabel: Value(episodeLabel),
      positionMs: Value(positionMs),
      durationMs: Value(durationMs),
      updatedAt: Value(updatedAt),
    );
  }

  factory WatchProgressData.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return WatchProgressData(
      itemKey: serializer.fromJson<String>(json['itemKey']),
      sourceKey: serializer.fromJson<String>(json['sourceKey']),
      vodId: serializer.fromJson<String>(json['vodId']),
      title: serializer.fromJson<String>(json['title']),
      coverUrl: serializer.fromJson<String>(json['coverUrl']),
      lineIndex: serializer.fromJson<int>(json['lineIndex']),
      episodeOrdinal: serializer.fromJson<int>(json['episodeOrdinal']),
      episodeLabel: serializer.fromJson<String>(json['episodeLabel']),
      positionMs: serializer.fromJson<int>(json['positionMs']),
      durationMs: serializer.fromJson<int>(json['durationMs']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'itemKey': serializer.toJson<String>(itemKey),
      'sourceKey': serializer.toJson<String>(sourceKey),
      'vodId': serializer.toJson<String>(vodId),
      'title': serializer.toJson<String>(title),
      'coverUrl': serializer.toJson<String>(coverUrl),
      'lineIndex': serializer.toJson<int>(lineIndex),
      'episodeOrdinal': serializer.toJson<int>(episodeOrdinal),
      'episodeLabel': serializer.toJson<String>(episodeLabel),
      'positionMs': serializer.toJson<int>(positionMs),
      'durationMs': serializer.toJson<int>(durationMs),
      'updatedAt': serializer.toJson<int>(updatedAt),
    };
  }

  WatchProgressData copyWith({
    String? itemKey,
    String? sourceKey,
    String? vodId,
    String? title,
    String? coverUrl,
    int? lineIndex,
    int? episodeOrdinal,
    String? episodeLabel,
    int? positionMs,
    int? durationMs,
    int? updatedAt,
  }) => WatchProgressData(
    itemKey: itemKey ?? this.itemKey,
    sourceKey: sourceKey ?? this.sourceKey,
    vodId: vodId ?? this.vodId,
    title: title ?? this.title,
    coverUrl: coverUrl ?? this.coverUrl,
    lineIndex: lineIndex ?? this.lineIndex,
    episodeOrdinal: episodeOrdinal ?? this.episodeOrdinal,
    episodeLabel: episodeLabel ?? this.episodeLabel,
    positionMs: positionMs ?? this.positionMs,
    durationMs: durationMs ?? this.durationMs,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  WatchProgressData copyWithCompanion(WatchProgressCompanion data) {
    return WatchProgressData(
      itemKey: data.itemKey.present ? data.itemKey.value : this.itemKey,
      sourceKey: data.sourceKey.present ? data.sourceKey.value : this.sourceKey,
      vodId: data.vodId.present ? data.vodId.value : this.vodId,
      title: data.title.present ? data.title.value : this.title,
      coverUrl: data.coverUrl.present ? data.coverUrl.value : this.coverUrl,
      lineIndex: data.lineIndex.present ? data.lineIndex.value : this.lineIndex,
      episodeOrdinal: data.episodeOrdinal.present
          ? data.episodeOrdinal.value
          : this.episodeOrdinal,
      episodeLabel: data.episodeLabel.present
          ? data.episodeLabel.value
          : this.episodeLabel,
      positionMs: data.positionMs.present
          ? data.positionMs.value
          : this.positionMs,
      durationMs: data.durationMs.present
          ? data.durationMs.value
          : this.durationMs,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('WatchProgressData(')
          ..write('itemKey: $itemKey, ')
          ..write('sourceKey: $sourceKey, ')
          ..write('vodId: $vodId, ')
          ..write('title: $title, ')
          ..write('coverUrl: $coverUrl, ')
          ..write('lineIndex: $lineIndex, ')
          ..write('episodeOrdinal: $episodeOrdinal, ')
          ..write('episodeLabel: $episodeLabel, ')
          ..write('positionMs: $positionMs, ')
          ..write('durationMs: $durationMs, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    itemKey,
    sourceKey,
    vodId,
    title,
    coverUrl,
    lineIndex,
    episodeOrdinal,
    episodeLabel,
    positionMs,
    durationMs,
    updatedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is WatchProgressData &&
          other.itemKey == this.itemKey &&
          other.sourceKey == this.sourceKey &&
          other.vodId == this.vodId &&
          other.title == this.title &&
          other.coverUrl == this.coverUrl &&
          other.lineIndex == this.lineIndex &&
          other.episodeOrdinal == this.episodeOrdinal &&
          other.episodeLabel == this.episodeLabel &&
          other.positionMs == this.positionMs &&
          other.durationMs == this.durationMs &&
          other.updatedAt == this.updatedAt);
}

class WatchProgressCompanion extends UpdateCompanion<WatchProgressData> {
  final Value<String> itemKey;
  final Value<String> sourceKey;
  final Value<String> vodId;
  final Value<String> title;
  final Value<String> coverUrl;
  final Value<int> lineIndex;
  final Value<int> episodeOrdinal;
  final Value<String> episodeLabel;
  final Value<int> positionMs;
  final Value<int> durationMs;
  final Value<int> updatedAt;
  final Value<int> rowid;
  const WatchProgressCompanion({
    this.itemKey = const Value.absent(),
    this.sourceKey = const Value.absent(),
    this.vodId = const Value.absent(),
    this.title = const Value.absent(),
    this.coverUrl = const Value.absent(),
    this.lineIndex = const Value.absent(),
    this.episodeOrdinal = const Value.absent(),
    this.episodeLabel = const Value.absent(),
    this.positionMs = const Value.absent(),
    this.durationMs = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  WatchProgressCompanion.insert({
    required String itemKey,
    required String sourceKey,
    required String vodId,
    required String title,
    this.coverUrl = const Value.absent(),
    this.lineIndex = const Value.absent(),
    this.episodeOrdinal = const Value.absent(),
    this.episodeLabel = const Value.absent(),
    this.positionMs = const Value.absent(),
    this.durationMs = const Value.absent(),
    required int updatedAt,
    this.rowid = const Value.absent(),
  }) : itemKey = Value(itemKey),
       sourceKey = Value(sourceKey),
       vodId = Value(vodId),
       title = Value(title),
       updatedAt = Value(updatedAt);
  static Insertable<WatchProgressData> custom({
    Expression<String>? itemKey,
    Expression<String>? sourceKey,
    Expression<String>? vodId,
    Expression<String>? title,
    Expression<String>? coverUrl,
    Expression<int>? lineIndex,
    Expression<int>? episodeOrdinal,
    Expression<String>? episodeLabel,
    Expression<int>? positionMs,
    Expression<int>? durationMs,
    Expression<int>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (itemKey != null) 'item_key': itemKey,
      if (sourceKey != null) 'source_key': sourceKey,
      if (vodId != null) 'vod_id': vodId,
      if (title != null) 'title': title,
      if (coverUrl != null) 'cover_url': coverUrl,
      if (lineIndex != null) 'line_index': lineIndex,
      if (episodeOrdinal != null) 'episode_ordinal': episodeOrdinal,
      if (episodeLabel != null) 'episode_label': episodeLabel,
      if (positionMs != null) 'position_ms': positionMs,
      if (durationMs != null) 'duration_ms': durationMs,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  WatchProgressCompanion copyWith({
    Value<String>? itemKey,
    Value<String>? sourceKey,
    Value<String>? vodId,
    Value<String>? title,
    Value<String>? coverUrl,
    Value<int>? lineIndex,
    Value<int>? episodeOrdinal,
    Value<String>? episodeLabel,
    Value<int>? positionMs,
    Value<int>? durationMs,
    Value<int>? updatedAt,
    Value<int>? rowid,
  }) {
    return WatchProgressCompanion(
      itemKey: itemKey ?? this.itemKey,
      sourceKey: sourceKey ?? this.sourceKey,
      vodId: vodId ?? this.vodId,
      title: title ?? this.title,
      coverUrl: coverUrl ?? this.coverUrl,
      lineIndex: lineIndex ?? this.lineIndex,
      episodeOrdinal: episodeOrdinal ?? this.episodeOrdinal,
      episodeLabel: episodeLabel ?? this.episodeLabel,
      positionMs: positionMs ?? this.positionMs,
      durationMs: durationMs ?? this.durationMs,
      updatedAt: updatedAt ?? this.updatedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (itemKey.present) {
      map['item_key'] = Variable<String>(itemKey.value);
    }
    if (sourceKey.present) {
      map['source_key'] = Variable<String>(sourceKey.value);
    }
    if (vodId.present) {
      map['vod_id'] = Variable<String>(vodId.value);
    }
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (coverUrl.present) {
      map['cover_url'] = Variable<String>(coverUrl.value);
    }
    if (lineIndex.present) {
      map['line_index'] = Variable<int>(lineIndex.value);
    }
    if (episodeOrdinal.present) {
      map['episode_ordinal'] = Variable<int>(episodeOrdinal.value);
    }
    if (episodeLabel.present) {
      map['episode_label'] = Variable<String>(episodeLabel.value);
    }
    if (positionMs.present) {
      map['position_ms'] = Variable<int>(positionMs.value);
    }
    if (durationMs.present) {
      map['duration_ms'] = Variable<int>(durationMs.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<int>(updatedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('WatchProgressCompanion(')
          ..write('itemKey: $itemKey, ')
          ..write('sourceKey: $sourceKey, ')
          ..write('vodId: $vodId, ')
          ..write('title: $title, ')
          ..write('coverUrl: $coverUrl, ')
          ..write('lineIndex: $lineIndex, ')
          ..write('episodeOrdinal: $episodeOrdinal, ')
          ..write('episodeLabel: $episodeLabel, ')
          ..write('positionMs: $positionMs, ')
          ..write('durationMs: $durationMs, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $MetaCacheTable extends MetaCache
    with TableInfo<$MetaCacheTable, MetaCacheData> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $MetaCacheTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _cacheKeyMeta = const VerificationMeta(
    'cacheKey',
  );
  @override
  late final GeneratedColumn<String> cacheKey = GeneratedColumn<String>(
    'cache_key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _payloadJsonMeta = const VerificationMeta(
    'payloadJson',
  );
  @override
  late final GeneratedColumn<String> payloadJson = GeneratedColumn<String>(
    'payload_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _expiresAtMeta = const VerificationMeta(
    'expiresAt',
  );
  @override
  late final GeneratedColumn<int> expiresAt = GeneratedColumn<int>(
    'expires_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _staleUntilMeta = const VerificationMeta(
    'staleUntil',
  );
  @override
  late final GeneratedColumn<int> staleUntil = GeneratedColumn<int>(
    'stale_until',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    cacheKey,
    payloadJson,
    expiresAt,
    staleUntil,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'meta_cache';
  @override
  VerificationContext validateIntegrity(
    Insertable<MetaCacheData> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('cache_key')) {
      context.handle(
        _cacheKeyMeta,
        cacheKey.isAcceptableOrUnknown(data['cache_key']!, _cacheKeyMeta),
      );
    } else if (isInserting) {
      context.missing(_cacheKeyMeta);
    }
    if (data.containsKey('payload_json')) {
      context.handle(
        _payloadJsonMeta,
        payloadJson.isAcceptableOrUnknown(
          data['payload_json']!,
          _payloadJsonMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_payloadJsonMeta);
    }
    if (data.containsKey('expires_at')) {
      context.handle(
        _expiresAtMeta,
        expiresAt.isAcceptableOrUnknown(data['expires_at']!, _expiresAtMeta),
      );
    } else if (isInserting) {
      context.missing(_expiresAtMeta);
    }
    if (data.containsKey('stale_until')) {
      context.handle(
        _staleUntilMeta,
        staleUntil.isAcceptableOrUnknown(data['stale_until']!, _staleUntilMeta),
      );
    } else if (isInserting) {
      context.missing(_staleUntilMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {cacheKey};
  @override
  MetaCacheData map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return MetaCacheData(
      cacheKey: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}cache_key'],
      )!,
      payloadJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}payload_json'],
      )!,
      expiresAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}expires_at'],
      )!,
      staleUntil: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}stale_until'],
      )!,
    );
  }

  @override
  $MetaCacheTable createAlias(String alias) {
    return $MetaCacheTable(attachedDatabase, alias);
  }
}

class MetaCacheData extends DataClass implements Insertable<MetaCacheData> {
  final String cacheKey;
  final String payloadJson;
  final int expiresAt;
  final int staleUntil;
  const MetaCacheData({
    required this.cacheKey,
    required this.payloadJson,
    required this.expiresAt,
    required this.staleUntil,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['cache_key'] = Variable<String>(cacheKey);
    map['payload_json'] = Variable<String>(payloadJson);
    map['expires_at'] = Variable<int>(expiresAt);
    map['stale_until'] = Variable<int>(staleUntil);
    return map;
  }

  MetaCacheCompanion toCompanion(bool nullToAbsent) {
    return MetaCacheCompanion(
      cacheKey: Value(cacheKey),
      payloadJson: Value(payloadJson),
      expiresAt: Value(expiresAt),
      staleUntil: Value(staleUntil),
    );
  }

  factory MetaCacheData.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return MetaCacheData(
      cacheKey: serializer.fromJson<String>(json['cacheKey']),
      payloadJson: serializer.fromJson<String>(json['payloadJson']),
      expiresAt: serializer.fromJson<int>(json['expiresAt']),
      staleUntil: serializer.fromJson<int>(json['staleUntil']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'cacheKey': serializer.toJson<String>(cacheKey),
      'payloadJson': serializer.toJson<String>(payloadJson),
      'expiresAt': serializer.toJson<int>(expiresAt),
      'staleUntil': serializer.toJson<int>(staleUntil),
    };
  }

  MetaCacheData copyWith({
    String? cacheKey,
    String? payloadJson,
    int? expiresAt,
    int? staleUntil,
  }) => MetaCacheData(
    cacheKey: cacheKey ?? this.cacheKey,
    payloadJson: payloadJson ?? this.payloadJson,
    expiresAt: expiresAt ?? this.expiresAt,
    staleUntil: staleUntil ?? this.staleUntil,
  );
  MetaCacheData copyWithCompanion(MetaCacheCompanion data) {
    return MetaCacheData(
      cacheKey: data.cacheKey.present ? data.cacheKey.value : this.cacheKey,
      payloadJson: data.payloadJson.present
          ? data.payloadJson.value
          : this.payloadJson,
      expiresAt: data.expiresAt.present ? data.expiresAt.value : this.expiresAt,
      staleUntil: data.staleUntil.present
          ? data.staleUntil.value
          : this.staleUntil,
    );
  }

  @override
  String toString() {
    return (StringBuffer('MetaCacheData(')
          ..write('cacheKey: $cacheKey, ')
          ..write('payloadJson: $payloadJson, ')
          ..write('expiresAt: $expiresAt, ')
          ..write('staleUntil: $staleUntil')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(cacheKey, payloadJson, expiresAt, staleUntil);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MetaCacheData &&
          other.cacheKey == this.cacheKey &&
          other.payloadJson == this.payloadJson &&
          other.expiresAt == this.expiresAt &&
          other.staleUntil == this.staleUntil);
}

class MetaCacheCompanion extends UpdateCompanion<MetaCacheData> {
  final Value<String> cacheKey;
  final Value<String> payloadJson;
  final Value<int> expiresAt;
  final Value<int> staleUntil;
  final Value<int> rowid;
  const MetaCacheCompanion({
    this.cacheKey = const Value.absent(),
    this.payloadJson = const Value.absent(),
    this.expiresAt = const Value.absent(),
    this.staleUntil = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  MetaCacheCompanion.insert({
    required String cacheKey,
    required String payloadJson,
    required int expiresAt,
    required int staleUntil,
    this.rowid = const Value.absent(),
  }) : cacheKey = Value(cacheKey),
       payloadJson = Value(payloadJson),
       expiresAt = Value(expiresAt),
       staleUntil = Value(staleUntil);
  static Insertable<MetaCacheData> custom({
    Expression<String>? cacheKey,
    Expression<String>? payloadJson,
    Expression<int>? expiresAt,
    Expression<int>? staleUntil,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (cacheKey != null) 'cache_key': cacheKey,
      if (payloadJson != null) 'payload_json': payloadJson,
      if (expiresAt != null) 'expires_at': expiresAt,
      if (staleUntil != null) 'stale_until': staleUntil,
      if (rowid != null) 'rowid': rowid,
    });
  }

  MetaCacheCompanion copyWith({
    Value<String>? cacheKey,
    Value<String>? payloadJson,
    Value<int>? expiresAt,
    Value<int>? staleUntil,
    Value<int>? rowid,
  }) {
    return MetaCacheCompanion(
      cacheKey: cacheKey ?? this.cacheKey,
      payloadJson: payloadJson ?? this.payloadJson,
      expiresAt: expiresAt ?? this.expiresAt,
      staleUntil: staleUntil ?? this.staleUntil,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (cacheKey.present) {
      map['cache_key'] = Variable<String>(cacheKey.value);
    }
    if (payloadJson.present) {
      map['payload_json'] = Variable<String>(payloadJson.value);
    }
    if (expiresAt.present) {
      map['expires_at'] = Variable<int>(expiresAt.value);
    }
    if (staleUntil.present) {
      map['stale_until'] = Variable<int>(staleUntil.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('MetaCacheCompanion(')
          ..write('cacheKey: $cacheKey, ')
          ..write('payloadJson: $payloadJson, ')
          ..write('expiresAt: $expiresAt, ')
          ..write('staleUntil: $staleUntil, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

abstract class _$AppDatabase extends GeneratedDatabase {
  _$AppDatabase(QueryExecutor e) : super(e);
  $AppDatabaseManager get managers => $AppDatabaseManager(this);
  late final $AppSettingsTable appSettings = $AppSettingsTable(this);
  late final $SourcesTable sources = $SourcesTable(this);
  late final $FavoritesTable favorites = $FavoritesTable(this);
  late final $WatchProgressTable watchProgress = $WatchProgressTable(this);
  late final $MetaCacheTable metaCache = $MetaCacheTable(this);
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
    appSettings,
    sources,
    favorites,
    watchProgress,
    metaCache,
  ];
}

typedef $$AppSettingsTableCreateCompanionBuilder =
    AppSettingsCompanion Function({
      required String key,
      required String value,
      required int updatedAt,
      Value<int> rowid,
    });
typedef $$AppSettingsTableUpdateCompanionBuilder =
    AppSettingsCompanion Function({
      Value<String> key,
      Value<String> value,
      Value<int> updatedAt,
      Value<int> rowid,
    });

class $$AppSettingsTableFilterComposer
    extends Composer<_$AppDatabase, $AppSettingsTable> {
  $$AppSettingsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get key => $composableBuilder(
    column: $table.key,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get value => $composableBuilder(
    column: $table.value,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$AppSettingsTableOrderingComposer
    extends Composer<_$AppDatabase, $AppSettingsTable> {
  $$AppSettingsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get key => $composableBuilder(
    column: $table.key,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get value => $composableBuilder(
    column: $table.value,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$AppSettingsTableAnnotationComposer
    extends Composer<_$AppDatabase, $AppSettingsTable> {
  $$AppSettingsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get key =>
      $composableBuilder(column: $table.key, builder: (column) => column);

  GeneratedColumn<String> get value =>
      $composableBuilder(column: $table.value, builder: (column) => column);

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $$AppSettingsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $AppSettingsTable,
          AppSetting,
          $$AppSettingsTableFilterComposer,
          $$AppSettingsTableOrderingComposer,
          $$AppSettingsTableAnnotationComposer,
          $$AppSettingsTableCreateCompanionBuilder,
          $$AppSettingsTableUpdateCompanionBuilder,
          (
            AppSetting,
            BaseReferences<_$AppDatabase, $AppSettingsTable, AppSetting>,
          ),
          AppSetting,
          PrefetchHooks Function()
        > {
  $$AppSettingsTableTableManager(_$AppDatabase db, $AppSettingsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$AppSettingsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$AppSettingsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$AppSettingsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> key = const Value.absent(),
                Value<String> value = const Value.absent(),
                Value<int> updatedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => AppSettingsCompanion(
                key: key,
                value: value,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String key,
                required String value,
                required int updatedAt,
                Value<int> rowid = const Value.absent(),
              }) => AppSettingsCompanion.insert(
                key: key,
                value: value,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$AppSettingsTable, AppSetting>(table),
                  BaseReferences<_$AppDatabase, $AppSettingsTable, AppSetting>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$AppSettingsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $AppSettingsTable,
      AppSetting,
      $$AppSettingsTableFilterComposer,
      $$AppSettingsTableOrderingComposer,
      $$AppSettingsTableAnnotationComposer,
      $$AppSettingsTableCreateCompanionBuilder,
      $$AppSettingsTableUpdateCompanionBuilder,
      (
        AppSetting,
        BaseReferences<_$AppDatabase, $AppSettingsTable, AppSetting>,
      ),
      AppSetting,
      PrefetchHooks Function()
    >;
typedef $$SourcesTableCreateCompanionBuilder = SourcesCompanion Function({
  required String sourceKey,
  required String name,
  Value<String> protocol,
  required String apiUrl,
  Value<String> detailUrl,
  Value<String> rulesJson,
  Value<bool> isAdult,
  Value<bool> enabled,
  Value<int> priority,
  Value<String> lastStatus,
  Value<int?> lastLatencyMs,
  Value<String> lastError,
  required int updatedAt,
  Value<int> rowid,
});
typedef $$SourcesTableUpdateCompanionBuilder = SourcesCompanion Function({
  Value<String> sourceKey,
  Value<String> name,
  Value<String> protocol,
  Value<String> apiUrl,
  Value<String> detailUrl,
  Value<String> rulesJson,
  Value<bool> isAdult,
  Value<bool> enabled,
  Value<int> priority,
  Value<String> lastStatus,
  Value<int?> lastLatencyMs,
  Value<String> lastError,
  Value<int> updatedAt,
  Value<int> rowid,
});

class $$SourcesTableFilterComposer
    extends Composer<_$AppDatabase, $SourcesTable> {
  $$SourcesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get sourceKey => $composableBuilder(
    column: $table.sourceKey,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get protocol => $composableBuilder(
    column: $table.protocol,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get apiUrl => $composableBuilder(
    column: $table.apiUrl,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get detailUrl => $composableBuilder(
    column: $table.detailUrl,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get rulesJson => $composableBuilder(
    column: $table.rulesJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get isAdult => $composableBuilder(
    column: $table.isAdult,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get enabled => $composableBuilder(
    column: $table.enabled,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get priority => $composableBuilder(
    column: $table.priority,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get lastStatus => $composableBuilder(
    column: $table.lastStatus,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get lastLatencyMs => $composableBuilder(
    column: $table.lastLatencyMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get lastError => $composableBuilder(
    column: $table.lastError,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$SourcesTableOrderingComposer
    extends Composer<_$AppDatabase, $SourcesTable> {
  $$SourcesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get sourceKey => $composableBuilder(
    column: $table.sourceKey,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get protocol => $composableBuilder(
    column: $table.protocol,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get apiUrl => $composableBuilder(
    column: $table.apiUrl,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get detailUrl => $composableBuilder(
    column: $table.detailUrl,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get rulesJson => $composableBuilder(
    column: $table.rulesJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get isAdult => $composableBuilder(
    column: $table.isAdult,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get enabled => $composableBuilder(
    column: $table.enabled,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get priority => $composableBuilder(
    column: $table.priority,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get lastStatus => $composableBuilder(
    column: $table.lastStatus,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get lastLatencyMs => $composableBuilder(
    column: $table.lastLatencyMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get lastError => $composableBuilder(
    column: $table.lastError,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$SourcesTableAnnotationComposer
    extends Composer<_$AppDatabase, $SourcesTable> {
  $$SourcesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get sourceKey =>
      $composableBuilder(column: $table.sourceKey, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<String> get protocol =>
      $composableBuilder(column: $table.protocol, builder: (column) => column);

  GeneratedColumn<String> get apiUrl =>
      $composableBuilder(column: $table.apiUrl, builder: (column) => column);

  GeneratedColumn<String> get detailUrl =>
      $composableBuilder(column: $table.detailUrl, builder: (column) => column);

  GeneratedColumn<String> get rulesJson =>
      $composableBuilder(column: $table.rulesJson, builder: (column) => column);

  GeneratedColumn<bool> get isAdult =>
      $composableBuilder(column: $table.isAdult, builder: (column) => column);

  GeneratedColumn<bool> get enabled =>
      $composableBuilder(column: $table.enabled, builder: (column) => column);

  GeneratedColumn<int> get priority =>
      $composableBuilder(column: $table.priority, builder: (column) => column);

  GeneratedColumn<String> get lastStatus => $composableBuilder(
    column: $table.lastStatus,
    builder: (column) => column,
  );

  GeneratedColumn<int> get lastLatencyMs => $composableBuilder(
    column: $table.lastLatencyMs,
    builder: (column) => column,
  );

  GeneratedColumn<String> get lastError =>
      $composableBuilder(column: $table.lastError, builder: (column) => column);

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $$SourcesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $SourcesTable,
          Source,
          $$SourcesTableFilterComposer,
          $$SourcesTableOrderingComposer,
          $$SourcesTableAnnotationComposer,
          $$SourcesTableCreateCompanionBuilder,
          $$SourcesTableUpdateCompanionBuilder,
          (Source, BaseReferences<_$AppDatabase, $SourcesTable, Source>),
          Source,
          PrefetchHooks Function()
        > {
  $$SourcesTableTableManager(_$AppDatabase db, $SourcesTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SourcesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SourcesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SourcesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> sourceKey = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<String> protocol = const Value.absent(),
                Value<String> apiUrl = const Value.absent(),
                Value<String> detailUrl = const Value.absent(),
                Value<String> rulesJson = const Value.absent(),
                Value<bool> isAdult = const Value.absent(),
                Value<bool> enabled = const Value.absent(),
                Value<int> priority = const Value.absent(),
                Value<String> lastStatus = const Value.absent(),
                Value<int?> lastLatencyMs = const Value.absent(),
                Value<String> lastError = const Value.absent(),
                Value<int> updatedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => SourcesCompanion(
                sourceKey: sourceKey,
                name: name,
                protocol: protocol,
                apiUrl: apiUrl,
                detailUrl: detailUrl,
                rulesJson: rulesJson,
                isAdult: isAdult,
                enabled: enabled,
                priority: priority,
                lastStatus: lastStatus,
                lastLatencyMs: lastLatencyMs,
                lastError: lastError,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String sourceKey,
                required String name,
                Value<String> protocol = const Value.absent(),
                required String apiUrl,
                Value<String> detailUrl = const Value.absent(),
                Value<String> rulesJson = const Value.absent(),
                Value<bool> isAdult = const Value.absent(),
                Value<bool> enabled = const Value.absent(),
                Value<int> priority = const Value.absent(),
                Value<String> lastStatus = const Value.absent(),
                Value<int?> lastLatencyMs = const Value.absent(),
                Value<String> lastError = const Value.absent(),
                required int updatedAt,
                Value<int> rowid = const Value.absent(),
              }) => SourcesCompanion.insert(
                sourceKey: sourceKey,
                name: name,
                protocol: protocol,
                apiUrl: apiUrl,
                detailUrl: detailUrl,
                rulesJson: rulesJson,
                isAdult: isAdult,
                enabled: enabled,
                priority: priority,
                lastStatus: lastStatus,
                lastLatencyMs: lastLatencyMs,
                lastError: lastError,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$SourcesTable, Source>(table),
                  BaseReferences<_$AppDatabase, $SourcesTable, Source>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$SourcesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $SourcesTable,
      Source,
      $$SourcesTableFilterComposer,
      $$SourcesTableOrderingComposer,
      $$SourcesTableAnnotationComposer,
      $$SourcesTableCreateCompanionBuilder,
      $$SourcesTableUpdateCompanionBuilder,
      (Source, BaseReferences<_$AppDatabase, $SourcesTable, Source>),
      Source,
      PrefetchHooks Function()
    >;
typedef $$FavoritesTableCreateCompanionBuilder = FavoritesCompanion Function({
  required String itemKey,
  Value<String> channel,
  required String sourceKey,
  required String vodId,
  required String title,
  Value<String> coverUrl,
  Value<String> status,
  Value<String> metaJson,
  required int updatedAt,
  Value<int> rowid,
});
typedef $$FavoritesTableUpdateCompanionBuilder = FavoritesCompanion Function({
  Value<String> itemKey,
  Value<String> channel,
  Value<String> sourceKey,
  Value<String> vodId,
  Value<String> title,
  Value<String> coverUrl,
  Value<String> status,
  Value<String> metaJson,
  Value<int> updatedAt,
  Value<int> rowid,
});

class $$FavoritesTableFilterComposer
    extends Composer<_$AppDatabase, $FavoritesTable> {
  $$FavoritesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get itemKey => $composableBuilder(
    column: $table.itemKey,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get channel => $composableBuilder(
    column: $table.channel,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get sourceKey => $composableBuilder(
    column: $table.sourceKey,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get vodId => $composableBuilder(
    column: $table.vodId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get coverUrl => $composableBuilder(
    column: $table.coverUrl,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get metaJson => $composableBuilder(
    column: $table.metaJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$FavoritesTableOrderingComposer
    extends Composer<_$AppDatabase, $FavoritesTable> {
  $$FavoritesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get itemKey => $composableBuilder(
    column: $table.itemKey,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get channel => $composableBuilder(
    column: $table.channel,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get sourceKey => $composableBuilder(
    column: $table.sourceKey,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get vodId => $composableBuilder(
    column: $table.vodId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get coverUrl => $composableBuilder(
    column: $table.coverUrl,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get metaJson => $composableBuilder(
    column: $table.metaJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$FavoritesTableAnnotationComposer
    extends Composer<_$AppDatabase, $FavoritesTable> {
  $$FavoritesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get itemKey =>
      $composableBuilder(column: $table.itemKey, builder: (column) => column);

  GeneratedColumn<String> get channel =>
      $composableBuilder(column: $table.channel, builder: (column) => column);

  GeneratedColumn<String> get sourceKey =>
      $composableBuilder(column: $table.sourceKey, builder: (column) => column);

  GeneratedColumn<String> get vodId =>
      $composableBuilder(column: $table.vodId, builder: (column) => column);

  GeneratedColumn<String> get title =>
      $composableBuilder(column: $table.title, builder: (column) => column);

  GeneratedColumn<String> get coverUrl =>
      $composableBuilder(column: $table.coverUrl, builder: (column) => column);

  GeneratedColumn<String> get status =>
      $composableBuilder(column: $table.status, builder: (column) => column);

  GeneratedColumn<String> get metaJson =>
      $composableBuilder(column: $table.metaJson, builder: (column) => column);

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $$FavoritesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $FavoritesTable,
          Favorite,
          $$FavoritesTableFilterComposer,
          $$FavoritesTableOrderingComposer,
          $$FavoritesTableAnnotationComposer,
          $$FavoritesTableCreateCompanionBuilder,
          $$FavoritesTableUpdateCompanionBuilder,
          (Favorite, BaseReferences<_$AppDatabase, $FavoritesTable, Favorite>),
          Favorite,
          PrefetchHooks Function()
        > {
  $$FavoritesTableTableManager(_$AppDatabase db, $FavoritesTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$FavoritesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$FavoritesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$FavoritesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> itemKey = const Value.absent(),
                Value<String> channel = const Value.absent(),
                Value<String> sourceKey = const Value.absent(),
                Value<String> vodId = const Value.absent(),
                Value<String> title = const Value.absent(),
                Value<String> coverUrl = const Value.absent(),
                Value<String> status = const Value.absent(),
                Value<String> metaJson = const Value.absent(),
                Value<int> updatedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => FavoritesCompanion(
                itemKey: itemKey,
                channel: channel,
                sourceKey: sourceKey,
                vodId: vodId,
                title: title,
                coverUrl: coverUrl,
                status: status,
                metaJson: metaJson,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String itemKey,
                Value<String> channel = const Value.absent(),
                required String sourceKey,
                required String vodId,
                required String title,
                Value<String> coverUrl = const Value.absent(),
                Value<String> status = const Value.absent(),
                Value<String> metaJson = const Value.absent(),
                required int updatedAt,
                Value<int> rowid = const Value.absent(),
              }) => FavoritesCompanion.insert(
                itemKey: itemKey,
                channel: channel,
                sourceKey: sourceKey,
                vodId: vodId,
                title: title,
                coverUrl: coverUrl,
                status: status,
                metaJson: metaJson,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$FavoritesTable, Favorite>(table),
                  BaseReferences<_$AppDatabase, $FavoritesTable, Favorite>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$FavoritesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $FavoritesTable,
      Favorite,
      $$FavoritesTableFilterComposer,
      $$FavoritesTableOrderingComposer,
      $$FavoritesTableAnnotationComposer,
      $$FavoritesTableCreateCompanionBuilder,
      $$FavoritesTableUpdateCompanionBuilder,
      (Favorite, BaseReferences<_$AppDatabase, $FavoritesTable, Favorite>),
      Favorite,
      PrefetchHooks Function()
    >;
typedef $$WatchProgressTableCreateCompanionBuilder =
    WatchProgressCompanion Function({
      required String itemKey,
      required String sourceKey,
      required String vodId,
      required String title,
      Value<String> coverUrl,
      Value<int> lineIndex,
      Value<int> episodeOrdinal,
      Value<String> episodeLabel,
      Value<int> positionMs,
      Value<int> durationMs,
      required int updatedAt,
      Value<int> rowid,
    });
typedef $$WatchProgressTableUpdateCompanionBuilder =
    WatchProgressCompanion Function({
      Value<String> itemKey,
      Value<String> sourceKey,
      Value<String> vodId,
      Value<String> title,
      Value<String> coverUrl,
      Value<int> lineIndex,
      Value<int> episodeOrdinal,
      Value<String> episodeLabel,
      Value<int> positionMs,
      Value<int> durationMs,
      Value<int> updatedAt,
      Value<int> rowid,
    });

class $$WatchProgressTableFilterComposer
    extends Composer<_$AppDatabase, $WatchProgressTable> {
  $$WatchProgressTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get itemKey => $composableBuilder(
    column: $table.itemKey,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get sourceKey => $composableBuilder(
    column: $table.sourceKey,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get vodId => $composableBuilder(
    column: $table.vodId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get coverUrl => $composableBuilder(
    column: $table.coverUrl,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get lineIndex => $composableBuilder(
    column: $table.lineIndex,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get episodeOrdinal => $composableBuilder(
    column: $table.episodeOrdinal,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get episodeLabel => $composableBuilder(
    column: $table.episodeLabel,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get positionMs => $composableBuilder(
    column: $table.positionMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get durationMs => $composableBuilder(
    column: $table.durationMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$WatchProgressTableOrderingComposer
    extends Composer<_$AppDatabase, $WatchProgressTable> {
  $$WatchProgressTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get itemKey => $composableBuilder(
    column: $table.itemKey,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get sourceKey => $composableBuilder(
    column: $table.sourceKey,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get vodId => $composableBuilder(
    column: $table.vodId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get coverUrl => $composableBuilder(
    column: $table.coverUrl,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get lineIndex => $composableBuilder(
    column: $table.lineIndex,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get episodeOrdinal => $composableBuilder(
    column: $table.episodeOrdinal,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get episodeLabel => $composableBuilder(
    column: $table.episodeLabel,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get positionMs => $composableBuilder(
    column: $table.positionMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get durationMs => $composableBuilder(
    column: $table.durationMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$WatchProgressTableAnnotationComposer
    extends Composer<_$AppDatabase, $WatchProgressTable> {
  $$WatchProgressTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get itemKey =>
      $composableBuilder(column: $table.itemKey, builder: (column) => column);

  GeneratedColumn<String> get sourceKey =>
      $composableBuilder(column: $table.sourceKey, builder: (column) => column);

  GeneratedColumn<String> get vodId =>
      $composableBuilder(column: $table.vodId, builder: (column) => column);

  GeneratedColumn<String> get title =>
      $composableBuilder(column: $table.title, builder: (column) => column);

  GeneratedColumn<String> get coverUrl =>
      $composableBuilder(column: $table.coverUrl, builder: (column) => column);

  GeneratedColumn<int> get lineIndex =>
      $composableBuilder(column: $table.lineIndex, builder: (column) => column);

  GeneratedColumn<int> get episodeOrdinal => $composableBuilder(
    column: $table.episodeOrdinal,
    builder: (column) => column,
  );

  GeneratedColumn<String> get episodeLabel => $composableBuilder(
    column: $table.episodeLabel,
    builder: (column) => column,
  );

  GeneratedColumn<int> get positionMs => $composableBuilder(
    column: $table.positionMs,
    builder: (column) => column,
  );

  GeneratedColumn<int> get durationMs => $composableBuilder(
    column: $table.durationMs,
    builder: (column) => column,
  );

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $$WatchProgressTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $WatchProgressTable,
          WatchProgressData,
          $$WatchProgressTableFilterComposer,
          $$WatchProgressTableOrderingComposer,
          $$WatchProgressTableAnnotationComposer,
          $$WatchProgressTableCreateCompanionBuilder,
          $$WatchProgressTableUpdateCompanionBuilder,
          (
            WatchProgressData,
            BaseReferences<
              _$AppDatabase,
              $WatchProgressTable,
              WatchProgressData
            >,
          ),
          WatchProgressData,
          PrefetchHooks Function()
        > {
  $$WatchProgressTableTableManager(_$AppDatabase db, $WatchProgressTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$WatchProgressTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$WatchProgressTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$WatchProgressTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> itemKey = const Value.absent(),
                Value<String> sourceKey = const Value.absent(),
                Value<String> vodId = const Value.absent(),
                Value<String> title = const Value.absent(),
                Value<String> coverUrl = const Value.absent(),
                Value<int> lineIndex = const Value.absent(),
                Value<int> episodeOrdinal = const Value.absent(),
                Value<String> episodeLabel = const Value.absent(),
                Value<int> positionMs = const Value.absent(),
                Value<int> durationMs = const Value.absent(),
                Value<int> updatedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => WatchProgressCompanion(
                itemKey: itemKey,
                sourceKey: sourceKey,
                vodId: vodId,
                title: title,
                coverUrl: coverUrl,
                lineIndex: lineIndex,
                episodeOrdinal: episodeOrdinal,
                episodeLabel: episodeLabel,
                positionMs: positionMs,
                durationMs: durationMs,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String itemKey,
                required String sourceKey,
                required String vodId,
                required String title,
                Value<String> coverUrl = const Value.absent(),
                Value<int> lineIndex = const Value.absent(),
                Value<int> episodeOrdinal = const Value.absent(),
                Value<String> episodeLabel = const Value.absent(),
                Value<int> positionMs = const Value.absent(),
                Value<int> durationMs = const Value.absent(),
                required int updatedAt,
                Value<int> rowid = const Value.absent(),
              }) => WatchProgressCompanion.insert(
                itemKey: itemKey,
                sourceKey: sourceKey,
                vodId: vodId,
                title: title,
                coverUrl: coverUrl,
                lineIndex: lineIndex,
                episodeOrdinal: episodeOrdinal,
                episodeLabel: episodeLabel,
                positionMs: positionMs,
                durationMs: durationMs,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$WatchProgressTable, WatchProgressData>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $WatchProgressTable,
                    WatchProgressData
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$WatchProgressTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $WatchProgressTable,
      WatchProgressData,
      $$WatchProgressTableFilterComposer,
      $$WatchProgressTableOrderingComposer,
      $$WatchProgressTableAnnotationComposer,
      $$WatchProgressTableCreateCompanionBuilder,
      $$WatchProgressTableUpdateCompanionBuilder,
      (
        WatchProgressData,
        BaseReferences<_$AppDatabase, $WatchProgressTable, WatchProgressData>,
      ),
      WatchProgressData,
      PrefetchHooks Function()
    >;
typedef $$MetaCacheTableCreateCompanionBuilder = MetaCacheCompanion Function({
  required String cacheKey,
  required String payloadJson,
  required int expiresAt,
  required int staleUntil,
  Value<int> rowid,
});
typedef $$MetaCacheTableUpdateCompanionBuilder = MetaCacheCompanion Function({
  Value<String> cacheKey,
  Value<String> payloadJson,
  Value<int> expiresAt,
  Value<int> staleUntil,
  Value<int> rowid,
});

class $$MetaCacheTableFilterComposer
    extends Composer<_$AppDatabase, $MetaCacheTable> {
  $$MetaCacheTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get cacheKey => $composableBuilder(
    column: $table.cacheKey,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get payloadJson => $composableBuilder(
    column: $table.payloadJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get expiresAt => $composableBuilder(
    column: $table.expiresAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get staleUntil => $composableBuilder(
    column: $table.staleUntil,
    builder: (column) => ColumnFilters(column),
  );
}

class $$MetaCacheTableOrderingComposer
    extends Composer<_$AppDatabase, $MetaCacheTable> {
  $$MetaCacheTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get cacheKey => $composableBuilder(
    column: $table.cacheKey,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get payloadJson => $composableBuilder(
    column: $table.payloadJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get expiresAt => $composableBuilder(
    column: $table.expiresAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get staleUntil => $composableBuilder(
    column: $table.staleUntil,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$MetaCacheTableAnnotationComposer
    extends Composer<_$AppDatabase, $MetaCacheTable> {
  $$MetaCacheTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get cacheKey =>
      $composableBuilder(column: $table.cacheKey, builder: (column) => column);

  GeneratedColumn<String> get payloadJson => $composableBuilder(
    column: $table.payloadJson,
    builder: (column) => column,
  );

  GeneratedColumn<int> get expiresAt =>
      $composableBuilder(column: $table.expiresAt, builder: (column) => column);

  GeneratedColumn<int> get staleUntil => $composableBuilder(
    column: $table.staleUntil,
    builder: (column) => column,
  );
}

class $$MetaCacheTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $MetaCacheTable,
          MetaCacheData,
          $$MetaCacheTableFilterComposer,
          $$MetaCacheTableOrderingComposer,
          $$MetaCacheTableAnnotationComposer,
          $$MetaCacheTableCreateCompanionBuilder,
          $$MetaCacheTableUpdateCompanionBuilder,
          (
            MetaCacheData,
            BaseReferences<_$AppDatabase, $MetaCacheTable, MetaCacheData>,
          ),
          MetaCacheData,
          PrefetchHooks Function()
        > {
  $$MetaCacheTableTableManager(_$AppDatabase db, $MetaCacheTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$MetaCacheTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$MetaCacheTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$MetaCacheTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> cacheKey = const Value.absent(),
                Value<String> payloadJson = const Value.absent(),
                Value<int> expiresAt = const Value.absent(),
                Value<int> staleUntil = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => MetaCacheCompanion(
                cacheKey: cacheKey,
                payloadJson: payloadJson,
                expiresAt: expiresAt,
                staleUntil: staleUntil,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String cacheKey,
                required String payloadJson,
                required int expiresAt,
                required int staleUntil,
                Value<int> rowid = const Value.absent(),
              }) => MetaCacheCompanion.insert(
                cacheKey: cacheKey,
                payloadJson: payloadJson,
                expiresAt: expiresAt,
                staleUntil: staleUntil,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$MetaCacheTable, MetaCacheData>(table),
                  BaseReferences<_$AppDatabase, $MetaCacheTable, MetaCacheData>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$MetaCacheTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $MetaCacheTable,
      MetaCacheData,
      $$MetaCacheTableFilterComposer,
      $$MetaCacheTableOrderingComposer,
      $$MetaCacheTableAnnotationComposer,
      $$MetaCacheTableCreateCompanionBuilder,
      $$MetaCacheTableUpdateCompanionBuilder,
      (
        MetaCacheData,
        BaseReferences<_$AppDatabase, $MetaCacheTable, MetaCacheData>,
      ),
      MetaCacheData,
      PrefetchHooks Function()
    >;

class $AppDatabaseManager {
  final _$AppDatabase _db;
  $AppDatabaseManager(this._db);
  $$AppSettingsTableTableManager get appSettings =>
      $$AppSettingsTableTableManager(_db, _db.appSettings);
  $$SourcesTableTableManager get sources =>
      $$SourcesTableTableManager(_db, _db.sources);
  $$FavoritesTableTableManager get favorites =>
      $$FavoritesTableTableManager(_db, _db.favorites);
  $$WatchProgressTableTableManager get watchProgress =>
      $$WatchProgressTableTableManager(_db, _db.watchProgress);
  $$MetaCacheTableTableManager get metaCache =>
      $$MetaCacheTableTableManager(_db, _db.metaCache);
}
