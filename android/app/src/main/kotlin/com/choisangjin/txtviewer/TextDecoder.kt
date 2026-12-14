package com.choisangjin.txtviewer

import java.io.*
import java.nio.charset.Charset
import java.nio.charset.CharacterCodingException

/** Retry legacy decoding from the start without retaining the input in memory. */
object TextDecoder {
    const val limit = 50L * 1024 * 1024
    fun convert(open: () -> InputStream, output: File, encoding: String? = null, preview: Boolean = false, maxBytes: Long = limit) {
        var bom = false
        fun attempt(forced: String?) {
            open().buffered().use { input ->
                input.mark(2)
                val a = input.read()
                val b = input.read()
                input.reset()
                val charset = when {
                    forced != null -> Charset.forName(forced)
                    a == 255 && b == 254 -> Charsets.UTF_16LE
                    a == 254 && b == 255 -> Charsets.UTF_16BE
                    else -> Charsets.UTF_8
                }
                bom = charset != Charsets.UTF_8
                val bounded = object : FilterInputStream(input) {
                    var bytes = 0L
                    override fun read(buffer: ByteArray, off: Int, len: Int): Int {
                        val n = super.read(buffer, off, len)
                        if (n > 0) bytes += n
                        require(bytes <= maxBytes) { "50MiB 이하의 TXT 파일을 선택해 주세요." }
                        return n
                    }
                }
                val reader = InputStreamReader(bounded, charset.newDecoder())
                var first = true
                var cr = false
                var valid = false
                output.bufferedWriter().use { writer ->
                    val buffer = CharArray(16384)
                    while (true) {
                        val count = reader.read(buffer)
                        if (count < 0) break
                        val normalized = StringBuilder(count)
                        for (i in 0 until count) {
                            val c = buffer[i]
                            require(c != '\u0000') { "지원하지 않는 텍스트 형식입니다." }
                            if (!(first && c == '\uFEFF') && !(cr && c == '\n')) {
                                if (!c.isWhitespace()) valid = true
                                normalized.append(if (c == '\r') '\n' else c)
                            }
                            first = false
                            cr = c == '\r'
                        }
                        writer.append(normalized)
                        if (preview) break
                    }
                }
                require(valid) { "비어 있는 TXT 파일입니다." }
            }
        }
        try { attempt(encoding) } catch (e: CharacterCodingException) {
            if (encoding != null || bom) throw e
            attempt("MS949")
        }
    }
}
