package com.choisangjin.txtviewer

import java.io.File
import java.nio.ByteBuffer
import org.junit.Assert.*
import org.junit.Test

class MemomentFontTest {
    @Test fun acceptsOnlyTheExpectedFamilyAndChecksBounds() {
        val file = File.createTempFile("family", ".ttf")
        try {
            fun font(family: String): ByteArray {
                val bytes = family.toByteArray(Charsets.UTF_16BE)
                return ByteBuffer.allocate(46 + bytes.size)
                    .putInt(0x00010000).putShort(1).putShort(0).putInt(0)
                    .putInt(0x6e616d65).putInt(0).putInt(28).putInt(18 + bytes.size)
                    .putShort(0).putShort(1).putShort(18)
                    .putShort(3).putShort(1).putShort(0).putShort(1)
                    .putShort(bytes.size.toShort()).putShort(0).put(bytes).array()
            }
            file.writeBytes(font("MemomentKkukkukk"))
            assertTrue(MemomentFont.matches(file))
            file.writeBytes(font("메모먼트 꾹꾹체"))
            assertTrue(MemomentFont.matches(file))
            file.writeBytes(font("Jua"))
            assertFalse(MemomentFont.matches(file))
            file.writeBytes(font("MemomentKkukkukk").copyOf(42))
            assertFalse(MemomentFont.matches(file))
        } finally { file.delete() }
    }
}
