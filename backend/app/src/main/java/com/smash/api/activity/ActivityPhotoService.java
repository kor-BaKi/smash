package com.smash.api.activity;

import com.smash.domain.user.DistinctNames;
import com.smash.common.exception.BusinessException;
import com.smash.domain.activity.Activity;
import com.smash.domain.activity.ActivityPhoto;
import com.smash.domain.activity.ActivityPhotoRepository;
import com.smash.domain.activity.ActivityRepository;
import com.smash.domain.user.User;
import com.smash.domain.user.UserRepository;
import lombok.RequiredArgsConstructor;
import org.springframework.beans.factory.annotation.Value; // application.yaml의 값을 필드에 주입 -> uploadDir, baseUrl 값을 미리 정해놓은 yaml에서 가져올 때 사용
import org.springframework.http.HttpHeaders; // HTTP 응답 헤더를 설정할 때 사용
import org.springframework.http.MediaType; // HTTP 미디어 타입 상수 모음 -> 파일 확장자로 Content-Type을 못 찾을 때 기본값으로 IMAGE_JPEG_VALUE 사용
import org.springframework.http.ResponseEntity;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.multipart.MultipartFile; // 클라이언트가 업로드한 파일을 받는 인터페이스 -> Flutter가 올린 이미지 파일ㅇ르 받을 때 사용

import java.io.IOException;
import java.io.InputStream;
import java.nio.file.Files;
import java.nio.file.Path; // 파일 / 디렉토리 경로를 표현하는 객체  -> String을 사용할 수도 있지만 String 경로보다 안전하고 OS 독립적
import java.nio.file.Paths; // Path 객체를 생성하는 유틸리티 클래스
import java.util.ArrayList;
import java.util.List;
import java.util.UUID; // 전 세계적으로 유일한 랜덤 문자열 생성 -> 여기서는 사진 파일명 중복 방지를 위해 사용

@Service
@RequiredArgsConstructor
public class ActivityPhotoService {

    private final ActivityPhotoRepository photoRepository;
    private final ActivityRepository activityRepository;
    private final UserRepository userRepository;

    @Value("${app.upload-dir:/home/baki/smash-files/photos}")
    private String uploadDir;

    @Value("${app.base-url:https://cju-smash.duckdns.org}")
    private String baseUrl;

    // 사진 업로드
    @Transactional
    public List<ActivityPhotoResponse> upload(
            Long activityId, List<MultipartFile> files, Long userId) {

        Activity activity = activityRepository.findById(activityId)
                .orElseThrow(() -> new BusinessException(
                        "RESOURCE_NOT_FOUND", "존재하지 않는 활동입니다."));

        User uploader = userRepository.findById(userId)
                .orElseThrow(() -> new BusinessException(
                        "RESOURCE_NOT_FOUND", "존재하지 않는 유저입니다."));

        // 저장 전에 모든 파일을 먼저 검증
        // 확장자는 사용자가 보낸 파일명이 아닌 파일 내용(매직 바이트)으로 서버가 결정
        List<String> extensions = new ArrayList<>();
        for (MultipartFile file : files) {
            String ext = detectExtension(file);
            if (ext == null) {
                throw new BusinessException(
                        "INVALID_FILE", "JPG, PNG, GIF, WEBP 이미지만 업로드할 수 있습니다."
                );
            }
            extensions.add(ext);
        }

        List<Path> saved = new ArrayList<>();
        try {
            for (int i = 0; i < files.size(); i++) {
                saved.add(store(activityId, files.get(i), extensions.get(i)));
            }
            for (Path path : saved) {
                photoRepository.save(ActivityPhoto.builder()
                        .activity(activity)
                        .uploadedBy(uploader)
                        .filePath(path.toString())
                        .build());
            }
        } catch (RuntimeException e) {
            // 한 장이라도 실패하면 이번에 저장한 파일을 모두 지운다 (DB는 롤백된다)
            saved.forEach(ActivityPhotoService::deleteQuietly);
            throw e;
        }

        return getPhotos(activityId);
    }

    // 촬영 위치 같은 메타데이터를 지우면서 저장한다. 원본을 그대로 저장하지 않는다
    private Path store(Long activityId, MultipartFile file, String extension) {
        // 활동별 디렉토리 생성
        Path activityDir = Paths.get(uploadDir, String.valueOf(activityId));
        try {
            Files.createDirectories(activityDir);
        } catch (IOException e) {
            throw new BusinessException("FILE_ERROR", "디렉토리 생성에 실패했습니다.");
        }

        Path filePath = activityDir.resolve(UUID.randomUUID() + extension);
        try {
            PhotoMetadataStripper.strip(file, filePath);
            return filePath;
        } catch (PhotoMetadataStripper.BrokenPhotoException e) {
            deleteQuietly(filePath);
            throw new BusinessException("INVALID_FILE", "손상된 사진은 업로드할 수 없습니다.");
        } catch (IOException e) {
            deleteQuietly(filePath);
            throw new BusinessException("FILE_ERROR", "파일 저장에 실패했습니다.");
        }
    }

    private static void deleteQuietly(Path path) {
        try {
            Files.deleteIfExists(path);
        } catch (IOException ignored) {
            // 원래 오류를 그대로 알린다
        }
    }

    // 사진 목록 조회
    @Transactional(readOnly = true)
    public List<ActivityPhotoResponse> getPhotos(Long activityId) {
        Activity activity = activityRepository.findById(activityId)
                .orElseThrow(() -> new BusinessException(
                        "RESOURCE_NOT_FOUND", "존재하지 않는 활동입니다."));

        DistinctNames names = DistinctNames.load(userRepository);
        return photoRepository.findByActivityOrderByCreatedAtAsc(activity)
                .stream()
                .map(photo -> ActivityPhotoResponse.of(photo, baseUrl, names))
                .toList();
    }

    // 사진 삭제
    @Transactional
    public void delete(Long photoId) {
        ActivityPhoto photo = photoRepository.findByIdForUpdate(photoId)
                .orElseThrow(() -> new BusinessException(
                        "RESOURCE_NOT_FOUND", "존재하지 않는 사진입니다."));

        // 파일 삭제
        try {
            Files.deleteIfExists(Paths.get(photo.getFilePath()));
        } catch (IOException e) {
            throw new BusinessException("FILE_ERROR", "파일 삭제에 실패했습니다.");
        }

        photoRepository.delete(photo);
    }

    // 파일 서빙
    // 이 메서드를 만든 이유 : 사진 파일은 서버에만 존재 -> Flutter에서 직접 서버 경로로 접근 불가해서 (접근 권한 X) API를 통해서 데이터를 받아옴
    public ResponseEntity<byte[]> serveFile(String filename) {
        // 모든 활동 디렉토리에서 파일 검색
        try {
            Path uploadPath = Paths.get(uploadDir);
            Path filePath = Files.walk(uploadPath) // .walk(uploadPath) : uploadPath 경로 아래 모든 파일 순회
                    .filter(p -> p.getFileName().toString().equals(filename))
                    .findFirst()
                    .orElseThrow(() -> new BusinessException(
                            "RESOURCE_NOT_FOUND", "파일을 찾을 수 없습니다."));

            // byte로 받는 이유 : 이미지 파일은 byte로 저장되어있음 (0, 1) -> 파일을 byte 배열로 읽어와서 이미지로 디코딩
            byte[] bytes = Files.readAllBytes(filePath);
            // 파일 확장자를 보고 MIME 타입을 감지
            String filename2 = filePath.getFileName().toString().toLowerCase();
            String contentType;
            if (filename2.endsWith(".png")) {
                contentType = "image/png";
            } else if (filename2.endsWith(".gif")) {
                contentType = "image/gif";
            } else if (filename2.endsWith(".webp")) {
                contentType = "image/webp";
            } else {
                contentType = "image/jpeg";
            }
            return ResponseEntity.ok()
                    .header(HttpHeaders.CONTENT_TYPE, contentType)
                    .body(bytes);

        } catch (IOException e) {
            throw new BusinessException("FILE_ERROR", "파일을 읽을 수 없습니다.");
        }
    }
    /*
        Flutter: Image.network("https://.../files/photos/a3f8c2d1.jpg")
            ↓
        서버: GET /files/photos/a3f8c2d1.jpg 요청 수신
            ↓
        Files.walk()로 파일 찾기
            ↓
        Files.readAllBytes()로 파일을 byte[]로 읽기
            ↓
        ResponseEntity에 byte[] + Content-Type 헤더 담아서 반환
            ↓
        Flutter: byte[]를 이미지로 디코딩해서 화면에 표시
     */

    private String detectExtension(MultipartFile file) {
        byte[] h;
        try (InputStream in = file.getInputStream()) {
            h = in.readNBytes(12);
        } catch (IOException e) {
            return null;
        }
        if (h.length < 4) return null;

        // JPEG: FF D8 FF
        if (h[0] == (byte) 0xFF && h[1] == (byte) 0xD8 && h[2] == (byte) 0xFF) return ".jpg";
        // PNG: 89 50 4E 47
        if (h[0] == (byte) 0x89 && h[1] == 0x50 && h[2] == 0x4E && h[3] == 0x47) return ".png";
        // GIF: 47 49 46 38
        if (h[0] == 0x47 && h[1] == 0x49 && h[2] == 0x46 && h[3] == 0x38) return ".gif";
        // WEBP: "RIFF" .... "WEBP"
        if (h.length >= 12
                && h[0] == 0x52 && h[1] == 0x49 && h[2] == 0x46 && h[3] == 0x46
                && h[8] == 0x57 && h[9] == 0x45 && h[10] == 0x42 && h[11] == 0x50) return ".webp";

        return null;
    }
}