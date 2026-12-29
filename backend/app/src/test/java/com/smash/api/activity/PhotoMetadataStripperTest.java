package com.smash.api.activity;

import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;
import org.springframework.core.io.ByteArrayResource;

import javax.imageio.ImageIO;
import java.awt.image.BufferedImage;
import java.io.ByteArrayInputStream;
import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Arrays;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

class PhotoMetadataStripperTest {

    @TempDir Path dir;

    private byte[] strip(byte[] photo) throws IOException {
        assertThat(TestPhotos.hasSecret(photo)).as("시험 사진에는 위치가 들어 있다").isTrue();
        return stripAny(photo);
    }

    private byte[] stripAny(byte[] photo) throws IOException {
        Path target = dir.resolve("out");
        PhotoMetadataStripper.strip(new ByteArrayResource(photo), target);
        return Files.readAllBytes(target);
    }

    private static int[] pixels(byte[] photo) throws IOException {
        BufferedImage image = ImageIO.read(new ByteArrayInputStream(photo));
        return image.getRGB(0, 0, image.getWidth(), image.getHeight(), null, 0, image.getWidth());
    }

    @ParameterizedTest
    @ValueSource(ints = {3, 6, 8})
    @DisplayName("JPEG: 위치는 모두 지우고 방향과 색 정보는 남기며, 화면의 점은 그대로다")
    void jpeg(int orientation) throws IOException {
        byte[] result = strip(TestPhotos.jpeg(orientation));

        assertThat(TestPhotos.hasSecret(result)).isFalse();
        assertThat(pixels(result)).isEqualTo(pixels(TestPhotos.encode("jpg")));
        // Exif에는 방향 하나만 있다: 항목 수 1, 번호 0x0112, 값
        int exif = TestPhotos.latin(result).indexOf("Exif\0\0") + 6;
        ByteBuffer tiff = ByteBuffer.wrap(result, exif, 26).slice();
        assertThat(tiff.getShort(8)).isEqualTo((short) 1);
        assertThat(tiff.getShort(10)).isEqualTo((short) 0x0112);
        assertThat(tiff.getShort(18)).isEqualTo((short) orientation);
        assertThat(TestPhotos.latin(result)).contains("ICC_PROFILE");
    }

    @Test
    @DisplayName("JPEG: 똑바로 찍은 사진에는 Exif를 남기지 않는다")
    void jpegUpright() throws IOException {
        assertThat(TestPhotos.latin(strip(TestPhotos.jpeg(1)))).doesNotContain("Exif");
    }

    @Test
    @DisplayName("JPEG: 끝 표시가 없는 사진은 끝 표시를 붙여 저장한다")
    void jpegWithoutEnd() throws IOException {
        byte[] plain = TestPhotos.encode("jpg");
        assertThat(stripAny(Arrays.copyOf(plain, plain.length - 2))).isEqualTo(stripAny(plain));
    }

    @Test
    @DisplayName("PNG: 위치는 지우고 방향은 남기며, 화면의 점은 그대로다")
    void png() throws IOException {
        byte[] result = strip(TestPhotos.png(6));

        assertThat(TestPhotos.hasSecret(result)).isFalse();
        assertThat(pixels(result)).isEqualTo(pixels(TestPhotos.encode("png")));
        int exif = TestPhotos.latin(result).indexOf("eXIf") + 4;
        assertThat(ByteBuffer.wrap(result).getShort(exif + 18)).isEqualTo((short) 6);
    }

    @Test
    @DisplayName("GIF: 설명과 XMP는 지우고 반복 설정은 남기며, 화면의 점은 그대로다")
    void gif() throws IOException {
        byte[] result = strip(TestPhotos.gif());

        assertThat(TestPhotos.hasSecret(result)).isFalse();
        assertThat(TestPhotos.latin(result)).contains("NETSCAPE2.0");
        assertThat(pixels(result)).isEqualTo(pixels(TestPhotos.encode("gif")));
    }

    @ParameterizedTest
    @ValueSource(ints = {1, 6})
    @DisplayName("WEBP: 위치는 지우고 방향은 남기며, 파일 크기와 표시를 맞게 고친다")
    void webp(int orientation) throws IOException {
        byte[] photo = TestPhotos.webp(orientation);
        byte[] result = strip(photo);
        String text = TestPhotos.latin(result);

        assertThat(TestPhotos.hasSecret(result)).isFalse();
        assertThat(ByteBuffer.wrap(result).order(ByteOrder.LITTLE_ENDIAN).getInt(4)).isEqualTo(result.length - 8);
        assertThat(result[20]).isEqualTo((byte) (orientation == 1 ? 0 : 0x08)); // Exif 표시만
        assertThat(text.contains("EXIF")).isEqualTo(orientation != 1);
        // 사진 데이터는 그대로다
        int from = TestPhotos.latin(photo).indexOf("VP8 ");
        assertThat(text).contains(TestPhotos.latin(Arrays.copyOfRange(photo, from, from + 30)));
    }

    @Test
    @DisplayName("구조를 읽을 수 없는 파일은 저장하지 않는다")
    void broken() {
        byte[] png = TestPhotos.png(1);
        byte[] webp = TestPhotos.webp(1);
        for (byte[] photo : new byte[][]{
                {(byte) 0xFF, (byte) 0xD8, (byte) 0xFF, (byte) 0xE0, 0, 0, 0, 0, 0, 0, 0, 0},
                {(byte) 0xFF, (byte) 0xD8, (byte) 0xFF, (byte) 0xE1, 0x7F, 0x7F, 1, 2, 3, 4, 5, 6},
                Arrays.copyOf(png, png.length / 2), Arrays.copyOf(webp, 40), Arrays.copyOf(webp, 12),
                Arrays.copyOf(TestPhotos.gif(), 30), TestPhotos.ascii("ftypheic----")}) {
            assertThatThrownBy(() -> stripAny(photo)).isInstanceOf(PhotoMetadataStripper.BrokenPhotoException.class);
        }
    }
}
