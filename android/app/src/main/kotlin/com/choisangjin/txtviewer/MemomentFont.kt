package com.choisangjin.txtviewer

import java.io.File
import java.io.RandomAccessFile

/** Check the family in the OpenType name table, independent of the picked filename. */
object MemomentFont {
    fun matches(file: File): Boolean = runCatching {
        RandomAccessFile(file, "r").use { input ->
            val signature = input.readInt()
            require(signature == 0x00010000 || signature == 0x4f54544f)
            val count = input.readUnsignedShort()
            require(count in 1..256)
            for (i in 0 until count) {
                input.seek(12L + 16L * i)
                if (input.readInt() != 0x6e616d65) continue // name
                input.skipBytes(4)
                val start = input.readInt().toLong()
                val length = input.readInt()
                require(start >= 0 && length >= 6 && start + length <= input.length())
                input.seek(start + 2)
                val records = input.readUnsignedShort()
                val strings = input.readUnsignedShort()
                require(6 + records * 12 <= strings && strings <= length)
                for (j in 0 until records) {
                    input.seek(start + 6L + 12L * j)
                    val platform = input.readUnsignedShort()
                    input.skipBytes(4)
                    val id = input.readUnsignedShort()
                    val size = input.readUnsignedShort()
                    val offset = strings + input.readUnsignedShort()
                    if (id != 1 && id != 16 || size > 256 || offset + size > length) continue
                    input.seek(start + offset)
                    val bytes = ByteArray(size)
                    input.readFully(bytes)
                    val name = String(bytes, if (platform == 1) Charsets.US_ASCII else Charsets.UTF_16BE)
                        .replace(" ", "")
                    if (name == "MemomentKkukkukk" || name == "메모먼트꾹꾹체") return@use true
                }
            }
            false
        }
    }.getOrDefault(false)
}
