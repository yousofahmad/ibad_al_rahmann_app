// GENERATED CODE - DO NOT MODIFY BY HAND
// NOTE: hand-written in the TypeAdapterGenerator style because the project
// has no build_runner / hive_generator in dev_dependencies. Regenerating
// with hive_generator would produce identical code for these fields.

part of 'mistake_model.dart';

// **************************************************************************
// TypeAdapterGenerator
// **************************************************************************

class MistakeModelAdapter extends TypeAdapter<MistakeModel> {
  @override
  final int typeId = 1;

  @override
  MistakeModel read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return MistakeModel(
      surah: fields[0] as int,
      ayah: fields[1] as int,
      wordPosition: fields[2] as int,
      wordId: fields[3] as int?,
      wordText: fields[4] as String,
      wordTextUnicode: fields[5] as String,
      mistakeTypeIndex: fields[6] as int,
      note: fields[7] as String,
      contextIndex: fields[8] as int,
      scopeIndex: fields[9] as int,
      studentId: fields[10] as String?,
      createdAt: fields[11] as DateTime?,
      updatedAt: fields[12] as DateTime?,
      // Fields 13/14 added 2026-12-14 (per-letter/tashkeel marking).
      // Records written before that have no 13/14 keys -> null =
      // whole word, exactly as they rendered before.
      letterIndex: fields[13] as int?,
      markIndex: fields[14] as int?,
    );
  }

  @override
  void write(BinaryWriter writer, MistakeModel obj) {
    writer
      ..writeByte(15)
      ..writeByte(0)
      ..write(obj.surah)
      ..writeByte(1)
      ..write(obj.ayah)
      ..writeByte(2)
      ..write(obj.wordPosition)
      ..writeByte(3)
      ..write(obj.wordId)
      ..writeByte(4)
      ..write(obj.wordText)
      ..writeByte(5)
      ..write(obj.wordTextUnicode)
      ..writeByte(6)
      ..write(obj.mistakeTypeIndex)
      ..writeByte(7)
      ..write(obj.note)
      ..writeByte(8)
      ..write(obj.contextIndex)
      ..writeByte(9)
      ..write(obj.scopeIndex)
      ..writeByte(10)
      ..write(obj.studentId)
      ..writeByte(11)
      ..write(obj.createdAt)
      ..writeByte(12)
      ..write(obj.updatedAt)
      ..writeByte(13)
      ..write(obj.letterIndex)
      ..writeByte(14)
      ..write(obj.markIndex);
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MistakeModelAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}
