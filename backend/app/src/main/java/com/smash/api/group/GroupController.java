package com.smash.api.group;

import org.springframework.security.core.annotation.AuthenticationPrincipal;
import com.smash.common.response.ApiResponse;
import jakarta.validation.Valid;
import lombok.RequiredArgsConstructor;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;

import java.util.List;

@RestController
@RequiredArgsConstructor
public class GroupController {

    private final GroupService groupService;

    @PostMapping("/api/v1/admin/groups")
    public ResponseEntity<ApiResponse<Void>> createGroups(
            @RequestBody @Valid GroupRequest request
    ) {
        groupService.createGroups(request);
        return ResponseEntity.ok(ApiResponse.success(null));
    }

    @GetMapping("/api/v1/groups")
    public ResponseEntity<ApiResponse<List<GroupResponse>>> getGroups() {
        return ResponseEntity.ok(ApiResponse.success(groupService.getGroups()));
    }

    // 부원용 조 편성표 (활동 중인 부원만)
    @GetMapping("/api/v1/groups/roster")
    public ResponseEntity<ApiResponse<List<GroupRosterResponse>>> getRoster(@AuthenticationPrincipal Long userId) {
        return ResponseEntity.ok(ApiResponse.success(groupService.getRoster(userId)));
    }

    @PatchMapping("/api/v1/admin/groups/{groupId}/leader")
    public ResponseEntity<ApiResponse<Void>> assignLeader(
            @PathVariable Long groupId,
            @RequestBody @Valid GroupRequest.LeaderRequest request
    ) {
        groupService.assignLeader(groupId, request);
        return ResponseEntity.ok(ApiResponse.success(null));
    }

    @DeleteMapping("/api/v1/admin/groups/{groupId}/leader")
    public ResponseEntity<ApiResponse<Void>> removeLeader(@PathVariable Long groupId) {
        groupService.removeLeader(groupId);
        return ResponseEntity.ok(ApiResponse.success(null));
    }

    // 부조장 지정
    @PatchMapping("/api/v1/admin/groups/{groupId}/vice-leader")
    public ResponseEntity<ApiResponse<GroupResponse>> assignViceLeader(
            @PathVariable Long groupId,
            @RequestBody @Valid GroupRequest.ViceLeaderRequest request) {
        return ResponseEntity.ok(ApiResponse.success(
                groupService.assignViceLeader(groupId, request.getViceLeaderUserId())));
    }

    // 부조장 해제
    @DeleteMapping("/api/v1/admin/groups/{groupId}/vice-leader")
    public ResponseEntity<ApiResponse<GroupResponse>> removeViceLeader(
            @PathVariable Long groupId) {
        return ResponseEntity.ok(ApiResponse.success(
                groupService.removeViceLeader(groupId)));
    }
}
