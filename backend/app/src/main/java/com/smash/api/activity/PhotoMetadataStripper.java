package com.smash.api.activity;

import org.springframework.core.io.InputStreamSource;

import java.io.BufferedInputStream;
import java.io.BufferedOutputStream;
import java.io.EOFException;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Arrays;
import java.util.Set;
import java.util.zip.CRC32;

/**
 * 사진 파일에서 촬영 위치, 촬영 시각, 기기 정보 같은 메타데이터를 빼고 저장한다.
 *
 * - 사진을 다시 압축하지 않고 파일 안의 조각만 골라 옮긴다. 화질이 그대로이고 용량은 늘지 않는다
 * - 화면에 필요한 조각만 옮긴다(허용 목록). 모르는 조각과 사진이 끝난 뒤에 붙은 데이터는 버린다
 * - 방향 정보만 새로 써서 남긴다. 없으면 세로로 찍은 사진이 옆으로 눕는다
 * - 조금씩 읽어 바로 쓰므로 사진 전체를 메모리에 올리지 않는다
 */
final class PhotoMetadataStripper {

    /** 구조를 읽을 수 없는 파일. 메타데이터를 지웠다고 확신할 수 없으므로 저장하지 않는다 */
    static class BrokenPhotoException extends IOException {
        BrokenPhotoException(String message) {
            super(message);
        }
    }

    private static final int EXIF_READ_LIMIT = 1 << 20;
    private static final Set<String> PNG_KEEP = Set.of("IHDR", "PLTE", "IDAT", "IEND", "tRNS", "cHRM", "gAMA", "iCCP",
            "sBIT", "sRGB", "cICP", "mDCV", "cLLI", "bKGD", "pHYs", "sPLT", "hIST", "acTL", "fcTL", "fdAT");
    private static final Set<String> WEBP_KEEP = Set.of("VP8X", "ICCP", "ANIM", "ANMF", "ALPH", "VP8 ", "VP8L");
    private static final Set<String> GIF_APPS_KEEP = Set.of("NETSCAPE2.0", "ANIMEXTS1.0"); // 반복 재생 설정

    private PhotoMetadataStripper() {
    }

    static void strip(InputStreamSource source, Path target) throws IOException {
        try {
            stripTo(source, target);
        } catch (EOFException e) {
            throw new BrokenPhotoException("파일이 중간에 끝남");
        }
    }

    private static void stripTo(InputStreamSource source, Path target) throws IOException {
        int webpOrientation = 1;
        long webpSize = 0;
        byte[] head;
        try (InputStream in = source.getInputStream()) {
            head = in.readNBytes(12);
        }
        boolean webp = head.length == 12 && ascii(head, 0, 4).equals("RIFF") && ascii(head, 8, 4).equals("WEBP");
        if (webp) { // 크기를 파일 맨 앞에 써야 해서 먼저 한 번 훑는다
            try (InputStream in = open(source)) {
                WebpScan scan = scanWebp(in);
                webpOrientation = scan.orientation;
                webpSize = scan.size;
            }
        }
        try (InputStream in = open(source);
             OutputStream out = new BufferedOutputStream(Files.newOutputStream(target), 1 << 16)) {
            if (webp) {
                webp(in, out, webpOrientation, webpSize);
            } else if (head.length > 2 && (head[0] & 0xFF) == 0xFF && (head[1] & 0xFF) == 0xD8) {
                jpeg(in, out);
            } else if (head.length > 4 && (head[0] & 0xFF) == 0x89 && ascii(head, 1, 3).equals("PNG")) {
                png(in, out);
            } else if (head.length > 6 && ascii(head, 0, 4).equals("GIF8")) {
                gif(in, out);
            } else {
                throw new BrokenPhotoException("지원하지 않는 형식");
            }
        }
    }

    // ---- JPEG: 표시(FF xx)로 나뉜 조각의 나열. 사진 데이터는 SOS(FF DA) 뒤에 온다

    private static void jpeg(InputStream in, OutputStream out) throws IOException {
        in.skipNBytes(2);
        out.write(0xFF);
        out.write(0xD8);
        boolean scanned = false;
        boolean orientationDone = false;
        int marker = nextMarker(in);
        while (marker != 0xD9) {
            if (marker < 0) {
                if (scanned) break; // 끝 표시가 없는 사진: 끝 표시를 붙여 마무리한다
                throw new EOFException();
            }
            if (marker == 0x01 || (marker >= 0xD0 && marker <= 0xD7)) { // 길이가 없는 표시
                marker = nextMarker(in);
                continue;
            }
            int length = (readByte(in) << 8 | readByte(in)) - 2;
            if (length < 0) throw new BrokenPhotoException("JPEG 조각의 길이가 잘못됨");
            byte[] body = readFully(in, length);
            if (marker == 0xE1 && startsWith(body, "Exif\0")) {
                int orientation = body.length > 6 ? orientation(Arrays.copyOfRange(body, 6, body.length)) : 1;
                if (orientation != 1 && !orientationDone) {
                    byte[] exif = concat("Exif\0\0".getBytes(StandardCharsets.US_ASCII), orientationTiff(orientation));
                    writeSegment(out, 0xE1, exif);
                    orientationDone = true;
                }
            } else if (keepJpeg(marker, body)) {
                writeSegment(out, marker, body);
            }
            if (marker == 0xDA) {
                scanned = true;
                marker = copyScan(in, out);
            } else {
                marker = nextMarker(in);
            }
        }
        out.write(0xFF);
        out.write(0xD9);
        // 끝 표시 뒤(HDR 보조 사진, 움직이는 사진의 영상 등)에도 위치가 들어 있을 수 있어 옮기지 않는다
    }

    private static boolean keepJpeg(int marker, byte[] body) {
        if (marker == 0xFE) return false;                 // 설명 글
        if (marker < 0xE0 || marker > 0xEF) return true;  // 사진을 그리는 데 필요한 표
        return switch (marker) {
            case 0xE0 -> startsWith(body, "JFIF\0");
            case 0xE2 -> startsWith(body, "ICC_PROFILE\0"); // 색 정보
            case 0xEE -> startsWith(body, "Adobe");         // 색 변환 방식
            default -> false;                               // Exif, XMP, IPTC, 제조사 정보
        };
    }

    /** 압축된 사진 데이터를 그대로 옮기고, 뒤에 나온 표시를 돌려준다 (파일이 끝나면 -1) */
    private static int copyScan(InputStream in, OutputStream out) throws IOException {
        int b;
        while ((b = in.read()) >= 0) {
            if (b != 0xFF) {
                out.write(b);
                continue;
            }
            int next = in.read();
            while (next == 0xFF) next = in.read();
            if (next < 0) return -1;
            if (next != 0x00 && (next < 0xD0 || next > 0xD7)) return next;
            out.write(0xFF);
            out.write(next);
        }
        return -1;
    }

    private static int nextMarker(InputStream in) throws IOException {
        int b = in.read();
        while (b >= 0) {
            if (b == 0xFF) {
                while (b == 0xFF) b = in.read();
                if (b != 0x00) return b;
            }
            b = in.read();
        }
        return -1;
    }

    private static void writeSegment(OutputStream out, int marker, byte[] body) throws IOException {
        out.write(0xFF);
        out.write(marker);
        out.write((body.length + 2) >> 8);
        out.write(body.length + 2);
        out.write(body);
    }

    // ---- PNG: 길이, 이름, 내용, 검사값으로 된 조각의 나열

    private static void png(InputStream in, OutputStream out) throws IOException {
        out.write(readFully(in, 8));
        boolean orientationDone = false;
        String type;
        do {
            byte[] header = readFully(in, 8);
            long length = Integer.toUnsignedLong(ByteBuffer.wrap(header).getInt());
            type = ascii(header, 4, 4);
            if (length > Integer.MAX_VALUE) throw new BrokenPhotoException("PNG 조각의 길이가 잘못됨");
            if (PNG_KEEP.contains(type)) {
                out.write(header);
                copy(in, out, length + 4);
            } else if (type.equals("eXIf")) {
                int orientation = orientation(readLimited(in, length));
                in.skipNBytes(4);
                if (orientation != 1 && !orientationDone) {
                    byte[] body = concat("eXIf".getBytes(StandardCharsets.US_ASCII), orientationTiff(orientation));
                    CRC32 crc = new CRC32();
                    crc.update(body);
                    out.write(ByteBuffer.allocate(4).putInt(body.length - 4).array());
                    out.write(body);
                    out.write(ByteBuffer.allocate(4).putInt((int) crc.getValue()).array());
                    orientationDone = true;
                }
            } else {
                in.skipNBytes(length + 4);
            }
        } while (!type.equals("IEND"));
    }

    // ---- GIF

    private static void gif(InputStream in, OutputStream out) throws IOException {
        byte[] header = readFully(in, 13);
        out.write(header);
        copyColorTable(in, out, header[10]);
        boolean hasImage = false;
        int block;
        while ((block = in.read()) != 0x3B) {
            if (block < 0) {
                if (hasImage) break;
                throw new EOFException();
            }
            if (block == 0x2C) {
                byte[] image = readFully(in, 9);
                out.write(block);
                out.write(image);
                copyColorTable(in, out, image[8]);
                out.write(readByte(in));
                subBlocks(in, out);
                hasImage = true;
            } else if (block == 0x21) {
                int label = readByte(in);
                int size = readByte(in);
                byte[] first = readFully(in, size);
                boolean keep = label == 0xF9 || label == 0x01
                        || (label == 0xFF && GIF_APPS_KEEP.contains(ascii(first, 0, first.length)));
                if (keep) {
                    out.write(block);
                    out.write(label);
                    out.write(size);
                    out.write(first);
                }
                if (size > 0) {
                    subBlocks(in, keep ? out : OutputStream.nullOutputStream());
                }
            } else if (block != 0x00) {
                throw new BrokenPhotoException("GIF 구조가 잘못됨");
            }
        }
        out.write(0x3B);
    }

    private static void copyColorTable(InputStream in, OutputStream out, byte flags) throws IOException {
        if ((flags & 0x80) != 0) {
            copy(in, out, 3L << ((flags & 0x07) + 1));
        }
    }

    private static void subBlocks(InputStream in, OutputStream out) throws IOException {
        int size;
        do {
            size = readByte(in);
            out.write(size);
            copy(in, out, size);
        } while (size > 0);
    }

    // ---- WEBP: RIFF 조각의 나열. 숫자는 작은 자리부터 쓴다

    private record WebpScan(int orientation, long size) {
    }

    private record Chunk(String type, long length) {
        long padded() {
            return length + (length & 1);
        }
    }

    private static WebpScan scanWebp(InputStream in) throws IOException {
        long left = webpHeader(in);
        int orientation = 1;
        long size = 4;
        boolean extended = false;
        boolean hasImage = false;
        for (Chunk c = nextChunk(in, left); c != null; c = nextChunk(in, left)) {
            left -= 8 + c.padded();
            if (WEBP_KEEP.contains(c.type)) {
                size += 8 + c.padded();
                extended |= c.type.equals("VP8X");
                hasImage |= c.type.startsWith("VP8") && !c.type.equals("VP8X") || c.type.equals("ANMF");
                skipChunk(in, c, 0);
            } else if (c.type.equals("EXIF")) {
                byte[] exif = in.readNBytes((int) Math.min(c.length, EXIF_READ_LIMIT));
                orientation = orientation(startsWith(exif, "Exif\0\0") ? Arrays.copyOfRange(exif, 6, exif.length) : exif);
                skipChunk(in, c, exif.length);
            } else {
                skipChunk(in, c, 0);
            }
        }
        if (!hasImage) throw new BrokenPhotoException("WEBP 안에 사진이 없음");
        if (!extended) orientation = 1; // 확장 형식이 아니면 방향 정보를 담을 수 없다
        return new WebpScan(orientation, orientation == 1 ? size : size + 8 + orientationTiff(orientation).length);
    }

    private static void webp(InputStream in, OutputStream out, int orientation, long size) throws IOException {
        long left = webpHeader(in);
        out.write("RIFF".getBytes(StandardCharsets.US_ASCII));
        out.write(littleEndian(size));
        out.write("WEBP".getBytes(StandardCharsets.US_ASCII));
        for (Chunk c = nextChunk(in, left); c != null; c = nextChunk(in, left)) {
            left -= 8 + c.padded();
            if (!WEBP_KEEP.contains(c.type)) {
                skipChunk(in, c, 0);
                continue;
            }
            out.write(c.type.getBytes(StandardCharsets.US_ASCII));
            out.write(littleEndian(c.length));
            long rest = c.length;
            if (c.type.equals("VP8X") && rest > 0) {
                int flags = readByte(in) & ~0x0C; // Exif 있음(08), XMP 있음(04)
                out.write(orientation == 1 ? flags : flags | 0x08);
                rest--;
            }
            copy(in, out, rest);
            if ((c.length & 1) == 1) {
                in.read(); // 마지막 조각은 채움 글자가 없을 수도 있다
                out.write(0);
            }
        }
        if (orientation != 1) {
            byte[] tiff = orientationTiff(orientation);
            out.write("EXIF".getBytes(StandardCharsets.US_ASCII));
            out.write(littleEndian(tiff.length));
            out.write(tiff);
        }
    }

    private static long webpHeader(InputStream in) throws IOException {
        byte[] head = readFully(in, 12);
        return Integer.toUnsignedLong(ByteBuffer.wrap(head).order(ByteOrder.LITTLE_ENDIAN).getInt(4)) - 4;
    }

    private static Chunk nextChunk(InputStream in, long left) throws IOException {
        if (left < 8) return null;
        byte[] head = readFully(in, 8);
        return new Chunk(ascii(head, 0, 4),
                Integer.toUnsignedLong(ByteBuffer.wrap(head).order(ByteOrder.LITTLE_ENDIAN).getInt(4)));
    }

    private static void skipChunk(InputStream in, Chunk chunk, long alreadyRead) throws IOException {
        in.skipNBytes(chunk.length - alreadyRead);
        if ((chunk.length & 1) == 1) in.read();
    }

    private static byte[] littleEndian(long value) {
        return ByteBuffer.allocate(4).order(ByteOrder.LITTLE_ENDIAN).putInt((int) value).array();
    }

    // ---- 방향 정보 (Exif는 TIFF 구조이고 방향은 0x0112번이다)

    /** 2~8이면 그 값, 없거나 읽을 수 없으면 1(그대로 보여 줌) */
    private static int orientation(byte[] tiff) {
        if (tiff.length < 14) return 1;
        ByteBuffer b = ByteBuffer.wrap(tiff)
                .order(tiff[0] == 'I' ? ByteOrder.LITTLE_ENDIAN : ByteOrder.BIG_ENDIAN);
        long start = Integer.toUnsignedLong(b.getInt(4));
        if (start + 2 > tiff.length) return 1;
        int count = Short.toUnsignedInt(b.getShort((int) start));
        for (int i = 0; i < count; i++) {
            long entry = start + 2 + 12L * i;
            if (entry + 12 > tiff.length) return 1;
            if (Short.toUnsignedInt(b.getShort((int) entry)) == 0x0112) {
                int value = Short.toUnsignedInt(b.getShort((int) entry + 8));
                return value >= 2 && value <= 8 ? value : 1;
            }
        }
        return 1;
    }

    /** 방향 한 가지만 든 Exif */
    private static byte[] orientationTiff(int orientation) {
        return ByteBuffer.allocate(26)
                .put((byte) 'M').put((byte) 'M').putShort((short) 42).putInt(8)
                .putShort((short) 1)
                .putShort((short) 0x0112).putShort((short) 3).putInt(1).putShort((short) orientation).putShort((short) 0)
                .putInt(0)
                .array();
    }

    // ---- 읽고 쓰기

    private static InputStream open(InputStreamSource source) throws IOException {
        return new BufferedInputStream(source.getInputStream(), 1 << 16);
    }

    private static int readByte(InputStream in) throws IOException {
        int b = in.read();
        if (b < 0) throw new EOFException();
        return b;
    }

    private static byte[] readFully(InputStream in, int length) throws IOException {
        byte[] bytes = in.readNBytes(length);
        if (bytes.length < length) throw new EOFException();
        return bytes;
    }

    private static byte[] readLimited(InputStream in, long length) throws IOException {
        byte[] bytes = readFully(in, (int) Math.min(length, EXIF_READ_LIMIT));
        in.skipNBytes(length - bytes.length);
        return bytes;
    }

    private static void copy(InputStream in, OutputStream out, long length) throws IOException {
        byte[] buffer = new byte[(int) Math.min(length, 8192)];
        while (length > 0) {
            int read = in.read(buffer, 0, (int) Math.min(length, buffer.length));
            if (read < 0) throw new EOFException();
            out.write(buffer, 0, read);
            length -= read;
        }
    }

    private static boolean startsWith(byte[] bytes, String prefix) {
        return ascii(bytes, 0, Math.min(prefix.length(), bytes.length)).equals(prefix);
    }

    private static String ascii(byte[] bytes, int from, int length) {
        return new String(bytes, from, length, StandardCharsets.ISO_8859_1);
    }

    private static byte[] concat(byte[] a, byte[] b) {
        return ByteBuffer.allocate(a.length + b.length).put(a).put(b).array();
    }
}
