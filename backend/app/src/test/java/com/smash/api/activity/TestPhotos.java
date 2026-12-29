package com.smash.api.activity;

import javax.imageio.ImageIO;
import java.awt.Color;
import java.awt.image.BufferedImage;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.UncheckedIOException;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.nio.charset.StandardCharsets;
import java.util.Base64;
import java.util.zip.CRC32;

/** 촬영 위치가 든 가짜 사진. 위치는 실제 장소와 관계없는 숫자다 */
final class TestPhotos {

    static final String SECRET = "SECRET-PLACE";                 // 글자로 든 위치, 시각, 기기 정보
    private static final int LATITUDE = 0x12345678;              // Exif GPS 칸의 숫자
    private static final byte[] LATITUDE_BYTES = ByteBuffer.allocate(4).putInt(LATITUDE).array();

    private TestPhotos() {
    }

    static boolean hasSecret(byte[] file) {
        String text = latin(file);
        return text.contains(SECRET) || text.contains(latin(LATITUDE_BYTES)) || text.contains("GPSLatitude");
    }

    static BufferedImage image() {
        BufferedImage image = new BufferedImage(24, 16, BufferedImage.TYPE_INT_RGB);
        for (int x = 0; x < 24; x++) {
            for (int y = 0; y < 16; y++) image.setRGB(x, y, new Color(x * 10, y * 15, 120).getRGB());
        }
        return image;
    }

    static byte[] encode(String format) {
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        try {
            ImageIO.write(image(), format, out);
        } catch (IOException e) {
            throw new UncheckedIOException(e);
        }
        return out.toByteArray();
    }

    /** 방향, 촬영 시각, 위도가 든 Exif (TIFF 구조) */
    static byte[] tiff(int orientation) {
        byte[] secret = (SECRET + "\0").getBytes(StandardCharsets.US_ASCII);
        ByteBuffer b = ByteBuffer.allocate(8 + 2 + 36 + 4 + 2 + 12 + 4 + 24 + secret.length);
        b.put((byte) 'M').put((byte) 'M').putShort((short) 42).putInt(8);
        b.putShort((short) 3);
        b.putShort((short) 0x0112).putShort((short) 3).putInt(1).putShort((short) orientation).putShort((short) 0);
        b.putShort((short) 0x0132).putShort((short) 2).putInt(secret.length).putInt(92); // 촬영 시각 칸
        b.putShort((short) 0x8825).putShort((short) 4).putInt(1).putInt(50);             // GPS 칸
        b.putInt(0);
        b.putShort((short) 1);
        b.putShort((short) 2).putShort((short) 5).putInt(3).putInt(68);                  // 위도 (분수 3개)
        b.putInt(0);
        b.putInt(LATITUDE).putInt(1).putInt(0).putInt(1).putInt(0).putInt(1);
        b.put(secret);
        return b.array();
    }

    /** Exif, XMP, IPTC, 설명 글, 사진 끝 뒤에 붙은 보조 사진까지 위치가 든 JPEG */
    static byte[] jpeg(int orientation) {
        byte[] plain = encode("jpg");
        return join(new byte[]{(byte) 0xFF, (byte) 0xD8},
                segment(0xE1, join(ascii("Exif\0\0"), tiff(orientation))),
                segment(0xE1, ascii("http://ns.adobe.com/xap/1.0/\0<x exif:GPSLatitude=\"1\"/>")),
                segment(0xE2, ascii("MPF\0" + SECRET)),
                segment(0xE2, ascii("ICC_PROFILE\0\1\1COLOR")),
                segment(0xED, ascii("Photoshop 3.0\0" + SECRET)),
                segment(0xFE, ascii(SECRET)),
                java.util.Arrays.copyOfRange(plain, 2, plain.length),
                ascii("보조" + SECRET), plain);
    }

    static byte[] png(int orientation) {
        byte[] plain = encode("png");
        int afterHeader = 8 + 25; // 서명, IHDR
        return join(java.util.Arrays.copyOf(plain, afterHeader),
                pngChunk("eXIf", tiff(orientation)),
                pngChunk("tEXt", ascii("Location\0" + SECRET)),
                pngChunk("iTXt", ascii("XML:com.adobe.xmp\0\0\0\0\0GPSLatitude")),
                java.util.Arrays.copyOfRange(plain, afterHeader, plain.length),
                ascii(SECRET));
    }

    static byte[] gif() {
        byte[] plain = encode("gif");
        int colors = (plain[10] & 0x80) != 0 ? 3 << ((plain[10] & 7) + 1) : 0;
        byte[] trailer = new byte[258]; // XMP가 GIF 안에서 끝나는 방식 (01 FF FE ... 00 00)
        trailer[0] = 1;
        for (int i = 1; i <= 256; i++) trailer[i] = (byte) (256 - i);
        byte[] secret = ascii(SECRET);
        return join(java.util.Arrays.copyOf(plain, 13 + colors),
                new byte[]{0x21, (byte) 0xFF, 11}, ascii("NETSCAPE2.0"), new byte[]{3, 1, 0, 0, 0},
                new byte[]{0x21, (byte) 0xFE, (byte) secret.length}, secret, new byte[]{0},
                new byte[]{0x21, (byte) 0xFF, 11}, ascii("XMP DataXMP"), ascii("<x GPSLatitude=\"1\"/>"), trailer,
                java.util.Arrays.copyOfRange(plain, 13 + colors, plain.length),
                secret);
    }

    /** 1x1 WEBP를 확장 형식으로 감싼 것 */
    static byte[] webp(int orientation) {
        byte[] simple = Base64.getDecoder().decode("UklGRiIAAABXRUJQVlA4IBYAAAAwAQCdASoBAAEADsD+JaQAA3AAAAAA");
        byte[] vp8x = new byte[10];
        vp8x[0] = 0x0C; // Exif와 XMP가 있음
        byte[] body = join(ascii("WEBP"), webpChunk("VP8X", vp8x),
                java.util.Arrays.copyOfRange(simple, 12, simple.length),
                webpChunk("EXIF", tiff(orientation)),
                webpChunk("XMP ", ascii("<x GPSLatitude=\"1\"/>")),
                webpChunk("ABCD", ascii(SECRET)));
        return join(ascii("RIFF"), little(body.length), body, ascii(SECRET));
    }

    private static byte[] segment(int marker, byte[] body) {
        int length = body.length + 2;
        return join(new byte[]{(byte) 0xFF, (byte) marker, (byte) (length >> 8), (byte) length}, body);
    }

    private static byte[] pngChunk(String type, byte[] body) {
        byte[] named = join(ascii(type), body);
        CRC32 crc = new CRC32();
        crc.update(named);
        return join(ByteBuffer.allocate(4).putInt(body.length).array(), named,
                ByteBuffer.allocate(4).putInt((int) crc.getValue()).array());
    }

    private static byte[] webpChunk(String type, byte[] body) {
        return join(ascii(type), little(body.length), body, new byte[body.length & 1]);
    }

    private static byte[] little(int value) {
        return ByteBuffer.allocate(4).order(ByteOrder.LITTLE_ENDIAN).putInt(value).array();
    }

    static byte[] ascii(String text) {
        return text.getBytes(StandardCharsets.ISO_8859_1);
    }

    static String latin(byte[] bytes) {
        return new String(bytes, StandardCharsets.ISO_8859_1);
    }

    static byte[] join(byte[]... parts) {
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        for (byte[] part : parts) out.writeBytes(part);
        return out.toByteArray();
    }
}
