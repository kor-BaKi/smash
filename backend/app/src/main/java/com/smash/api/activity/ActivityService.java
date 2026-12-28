package com.smash.api.activity;

import com.smash.domain.user.DistinctNames;
import com.smash.api.guarantee.GuaranteeCounter;
import com.smash.domain.group.GroupRepository;
import java.util.Set;
import com.smash.api.guarantee.GuaranteePeriod;
import com.smash.api.guarantee.GuaranteePeriodService;
import com.smash.common.exception.BusinessException;
import com.smash.domain.activity.Activity;
import com.smash.domain.activity.ActivityRepository;
import com.smash.domain.activity.ActivityType;
import com.smash.domain.group.TimeSlot;
import com.smash.domain.participation.Participation;
import com.smash.domain.participation.ParticipationRepository;
import com.smash.domain.participation.ParticipationType;
import com.smash.domain.participation.TravelType;
import com.smash.domain.user.User;
import com.smash.domain.user.UserRepository;
import com.smash.scheduler.ActivityScheduler;
import lombok.RequiredArgsConstructor;
import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.LocalDate;
import java.time.LocalTime;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.stream.Collectors;

@Service
@RequiredArgsConstructor
public class ActivityService {

    private final ActivityRepository activityRepository;
    private final ParticipationRepository participationRepository;
    private final UserRepository userRepository;
    private final ActivityScheduler activityScheduler;
    private final GuaranteePeriodService periodService;
    private final GroupRepository groupRepository;
    private final GuaranteeCounter guaranteeCounter;

    // D-1. 오늘 내 활동 조회
    @Transactional
    public List<ActivityResponse> getTodayActivities(Long userId) {
        User user = getUser(userId);
        LocalDate today = LocalDate.now();

        List<Activity> todayActivities = activityRepository.findByActivityDate(today);

        // 활동 ID 목록 추출
        List<Long> activityIds = todayActivities.stream()
                .map(Activity::getId)
                .toList();

        // participation을 한 번에 조회
        List<Participation> myParticipations = participationRepository
                .findByActivityIdInAndUserId(activityIds, userId).stream()
                .filter(p -> !p.isNotRevived()).toList();

        // activityId → participation 맵으로 변환
        Map<Long, Participation> participationMap = myParticipations.stream()
                .collect(Collectors.toMap(
                        p -> p.getActivity().getId(),
                        p -> p
                ));

        List<ActivityResponse> responses = new ArrayList<>();
        for (Activity activity : todayActivities) {
            if (activity.isCancelled()) continue;

            boolean isMyGroup = user.getGroupId() != null &&
                    user.getGroupId().equals(activity.getGroup().getId());

            List<String> buttons = resolvedButtons(userId, activity, isMyGroup);
            boolean voteClosed = activity.isVoteClosed();

            Participation myParticipation = participationMap.get(activity.getId());

            responses.add(ActivityResponse.builder()
                    .activityId(activity.getId())
                    .activityDate(activity.getActivityDate())
                    .groupId(activity.getGroup().getId())
                    .groupLabel(activity.getGroup().getLabel())
                    .activityType(activity.getActivityType())
                    .isMyGroup(isMyGroup)
                    .availableButtons(buttons)
                    .myParticipation(myParticipation == null ? null
                            : ActivityResponse.ParticipationInfo.builder()
                            .participationId(myParticipation.getId())
                            .type(myParticipation.getType().name())
                            .targetActivityId(myParticipation.getCarryoverTarget() == null
                                              ? null : myParticipation.getCarryoverTarget().getId())
                            .targetDate(myParticipation.usedCarryoverDate())
                            .travelType(myParticipation.getTravelType() == null
                                        ? null : myParticipation.getTravelType().name())
                            .build())
                    .voteClosed(voteClosed)
                    .build());
        }

        return responses;
    }

    // D-2. 참여 응답 (이월 포함 통합)
    @Transactional
    public void participate(Long userId, Long activityId, ParticipationRequest request) {
        User user = getUserForUpdate(userId);
        Activity activity = getActivity(activityId);

        // 투표 마감 확인
        if (activity.isVoteClosed()) {
            throw new BusinessException("VOTE_CLOSED", "투표가 마감되었습니다.");
        }

        // 취소된 활동 확인
        if (activity.isCancelled()) {
            throw new BusinessException(
                    "INVALID_REQUEST", "취소된 활동입니다."
            );
        }

        // 서버가 내려준 버튼 목록에 없는 응답 거부
        boolean isMyGroup = user.getGroupId() != null && user.getGroupId().equals(activity.getGroup().getId());
        String requestedButton = request.getType() == ParticipationType.REGULAR ? "ATTEND" : request.getType().name();
        if (!resolvedButtons(userId, activity, isMyGroup).contains(requestedButton)) {
            throw new BusinessException(
                    "INVALID_REQUEST", "선택할 수 없는 응답입니다."
            );
        }

        // CARRYOVER 추가 검증. 이월에 쓸 날은 활동 id(옛 앱)나 날짜(새 앱)로 받고, 어느 쪽이든 후보를 다시 구해 확인한다
        Activity carryoverTarget = null;
        LocalDate carryoverDate = null;
        if (request.getType() == ParticipationType.CARRYOVER) {
            Long targetId = request.getTargetActivityId();
            LocalDate targetDate = request.getTargetDate();
            if (targetId == null && targetDate == null) {
                throw new BusinessException("INVALID_INPUT", "이월 대상 활동을 선택해주세요.");
            }
            if (targetId != null) {
                carryoverTarget = getActivity(targetId);
            }

            CarryoverCandidateResponse candidate = getCarryoverCandidates(userId, activityId, targetDate != null)
                    .stream()
                    .filter(c -> targetId == null || targetId.equals(c.getTargetActivityId()))
                    .filter(c -> targetDate == null || targetDate.equals(c.getDate()))
                    .findFirst()
                    .orElseThrow(() -> new BusinessException(
                            "INVALID_CARRYOVER_TARGET", "이월 대상으로 선택할 수 없는 날짜입니다."));

            // 날짜로 골랐어도 그 날의 활동이 이미 있으면 함께 저장한다. 예정 날짜면 활동 없이 날짜만 남는다
            if (carryoverTarget == null && candidate.getTargetActivityId() != null) {
                carryoverTarget = getActivity(candidate.getTargetActivityId());
            }
            carryoverDate = candidate.getDate();
            // 취소된 활동의 이월이 이 날짜를 쥐고 있으면 내려놓게 한다 (유니크 제약에 막히지 않게)
            releaseAndFlush(participationRepository.findCarryoversHolding(List.of(userId), List.of(carryoverDate))
                    .stream().filter(p -> p.getActivity().isCancelled()).toList());
        }

        // upsert: 있으면 수정, 없으면 생성
        Participation participation = participationRepository
                .findByActivityAndUser(activity, user).orElse(null);

        try {
            if (participation == null) {
                participationRepository.saveAndFlush(Participation.builder()
                        .activity(activity).user(user).type(request.getType())
                        .carryoverTarget(carryoverTarget).carryoverTargetDate(carryoverDate).build());
            } else {
                participation.updateType(request.getType(), carryoverTarget, carryoverDate);
                participationRepository.saveAndFlush(participation);
            }
        } catch (DataIntegrityViolationException e) {
            // 동시 요청으로 위 검증을 둘 다 통과해도 DB 유니크 제약이 마지막 방어선
            if (carryoverDate != null) {
                throw new BusinessException("INVALID_CARRYOVER_TARGET", "이미 이월에 사용한 날짜입니다.");
            }
            throw e;
        }
    }

    // D-3. 이월 후보 조회 (옛 앱: 활동 행이 있는 날만)
    @Transactional(readOnly = true)
    public List<CarryoverCandidateResponse> getCarryoverCandidates(Long userId, Long activityId) {
        return getCarryoverCandidates(userId, activityId, false);
    }

    // includePlanned: 아직 활동 행이 없는 예정 날짜도 함께 준다. 예정 날짜는 targetActivityId가 null이라 옛 앱은 읽지 못한다
    @Transactional(readOnly = true)
    public List<CarryoverCandidateResponse> getCarryoverCandidates(
            Long userId, Long activityId, boolean includePlanned) {
        User user = getUser(userId);
        Activity activity = getActivity(activityId);
        LocalDate today = activity.getActivityDate();

        // 이월 가능 범위 = 응답하려는 활동 날짜의 보장 기간 (회차 안이면 그 회차, 아니면 회차가 덮지 않은 달력 구간)
        GuaranteePeriod period = periodService.periodFor(today);
        LocalDate start = period.startDate();
        LocalDate end = period.endDate();

        // 같은 보장 기간의 본인 조 활동 조회
        List<Activity> myGroupActivities = activityRepository
                .findActivitiesByGroupAndMonth(user.getGroupId(), start, end);

        // 이미 이월에 쓴 날짜 (활동 id로 쓴 것과 날짜로 쓴 것 모두)
        Set<LocalDate> usedDates = Set.copyOf(participationRepository.findUsedCarryoverDates(userId, start, end));

        List<CarryoverCandidateResponse> candidates = new ArrayList<>();

        for (Activity act : myGroupActivities) {
            if (act.getId().equals(activityId)) continue;

            // 자유활동 날은 이월 후보가 아니다 (정규활동을 채우는 이월이므로. 응답 검증에도 같은 메서드를 쓰므로 선택도 막힌다)
            if (act.getActivityType() == ActivityType.FREE) continue;

            // 이미 자격 빠진 날 제외
            if (usedDates.contains(act.getActivityDate())) continue;

            if (act.getActivityDate().isAfter(today)) {
                // 미래 -> FUTURE
                candidates.add(CarryoverCandidateResponse.builder()
                        .targetActivityId(act.getId()).date(act.getActivityDate()).status("FUTURE").build());
            } else if (act.getActivityDate().isBefore(today)) {
                // 과거 -> 정규 참여 안 했으면 PAST_ABSENT (hasRegularAttend)
                boolean attended = participationRepository.existsByUserAndActivityAndType(
                        user, act, ParticipationType.REGULAR
                );
                if (!attended) {
                    candidates.add(CarryoverCandidateResponse.builder()
                            .targetActivityId(act.getId()).date(act.getActivityDate()).status("PAST_ABSENT").build());
                }
            }
        }

        if (includePlanned && user.getGroupId() != null) {
            groupRepository.findById(user.getGroupId()).ifPresent(group ->
                    guaranteeCounter.projectedDates(group, period).stream()
                            .filter(date -> date.isAfter(today) && !usedDates.contains(date))
                            .forEach(date -> candidates.add(CarryoverCandidateResponse.builder()
                                    .targetActivityId(null).date(date).status("FUTURE").build())));
        }

        return candidates;
    }

    // D-4. 응답 취소
    @Transactional
    public void cancelParticipation(Long userId, Long activityId) {
        User user = getUserForUpdate(userId);
        Activity activity = getActivity(activityId);

        if (activity.isVoteClosed()) {
            throw new BusinessException("VOTE_CLOSED", "투표가 마감되어 취소할 수 없습니다.");
        }

        Participation participation = participationRepository
                .findByActivityAndUser(activity, user)
                .filter(p -> !p.isNotRevived())
                .orElseThrow(() -> new BusinessException(
                        "RESOURCE_NOT_FOUND", "응답 기록이 없습니다."
                ));

        participationRepository.delete(participation);
    }

    // D-5. 활동 상세 조회
    @Transactional(readOnly = true)
    public ActivityDetailResponse getActivityDetail(Long userId, Long activityId) {
        Activity activity = getActivity(activityId);

        List<Participation> participations = responsesOf(activity);
        DistinctNames names = DistinctNames.load(userRepository);

        // 유형별로 분류
        List<ActivityDetailResponse.UserInfo> regular = new ArrayList<>();
        List<ActivityDetailResponse.UserInfo> carryover = new ArrayList<>();
        List<ActivityDetailResponse.UserInfo> otherGroup = new ArrayList<>();
        List<ActivityDetailResponse.UserInfo> freeAttend = new ArrayList<>();
        List<ActivityDetailResponse.UserInfo> absent = new ArrayList<>();

        for (Participation p : participations) {
            ActivityDetailResponse.UserInfo info = ActivityDetailResponse.UserInfo.builder()
                    .userId(p.getUser().getId())
                    .name(p.getUser().getName())
                    .distinctName(names.of(p.getUser()))
                    .travelType(p.getTravelType() == null ? null : p.getTravelType().name())
                    .build();

            switch (p.getType()) {
                case REGULAR ->  regular.add(info);
                case CARRYOVER -> carryover.add(info);
                case OTHER_GROUP -> otherGroup.add(info);
                case FREE_ATTEND -> freeAttend.add(info);
                case ABSENT -> absent.add(info);
            }
        }
        return ActivityDetailResponse.builder()
                .activityId(activity.getId())
                .activityDate(activity.getActivityDate())
                .groupLabel(activity.getGroup().getLabel())
                .activityType(activity.getActivityType().name())
                .isCancelled(activity.isCancelled())
                .summary(ActivityDetailResponse.Summary.builder()
                        .regular(regular.size())
                        .carryover(carryover.size())
                        .otherGroup(otherGroup.size())
                        .freeAttend(freeAttend.size())
                        .absent(absent.size())
                        .build())
                .participants(ActivityDetailResponse.Participants.builder()
                        .regular(regular)
                        .carryover(carryover)
                        .otherGroup(otherGroup)
                        .freeAttend(freeAttend)
                        .absent(absent)
                        .build())
                .build();
    }

    // D-6. 날짜별 활동 목록 (임원)
    @Transactional(readOnly = true)
    public List<ActivitySummaryResponse> getActivitiesByDate(String dateStr) {
        LocalDate date = (dateStr == null) ? LocalDate.now() : LocalDate.parse(dateStr);
        List<Activity> activities = activityRepository.findByActivityDate(date);

        return activities.stream()
                .map(activity -> {
                    List<Participation> participations = responsesOf(activity);
                    return ActivitySummaryResponse.builder()
                            .activityId(activity.getId())
                            .activityDate(activity.getActivityDate())
                            .groupLabel(activity.getGroup().getLabel())
                            .activityType(activity.getActivityType().name())
                            .isCancelled(activity.isCancelled())
                            .summary(ActivityDetailResponse.Summary.builder()
                                    .regular((int) participations.stream()
                                            .filter(p -> p.getType() == ParticipationType.REGULAR).count())
                                    .carryover((int) participations.stream()
                                            .filter(p -> p.getType() == ParticipationType.CARRYOVER).count())
                                    .otherGroup((int) participations.stream()
                                            .filter(p -> p.getType() == ParticipationType.OTHER_GROUP).count())
                                    .freeAttend((int) participations.stream()
                                            .filter(p -> p.getType() == ParticipationType.FREE_ATTEND).count())
                                    .absent((int) participations.stream()
                                            .filter(p -> p.getType() == ParticipationType.ABSENT).count())
                                    .build())
                            .build();
                })
                .toList();
    }

    // D-7. 활동 수동 제어 (임원)
    @Transactional
    public void updateActivity(Long activityId, ActivityUpdateRequest request) {
        boolean restoring = Boolean.FALSE.equals(request.getIsCancelled());
        if (restoring) {
            userRepository.findAllForUpdate(); // 이월과 정규 참여가 끼어들지 못하게 한다. 첫 조회여야 한다
        }
        Activity activity = getActivity(activityId);

        if (restoring && activity.isCancelled()) {
            settleCarryovers(activity);
        }
        if (request.getIsCancelled() != null) {
            activity.cancel(request.getIsCancelled());
        }
        if (request.getActivityType() != null) {
            activity.changeType(request.getActivityType());
        }
    }

    /** 부원 한 명의 하루. 한 날짜는 이월 한 번이나 정규 참여 한 번에만 쓸 수 있다 */
    private record UserDay(Long userId, LocalDate date) {
    }

    /**
     * 취소한 활동을 복구하기 직전에 날짜의 주인을 정한다.
     * - 이 활동에 한 이월: 그 날짜를 다른 이월이나 정규 참여에 썼으면 내려놓은 채로 두고, 아니면 되살린다.
     * - 이 활동에 한 정규 참여: 취소된 사이에 같은 날짜를 쓰는 이월이 되살아났으면 그 이월을 내려놓게 한다.
     */
    private void settleCarryovers(Activity activity) {
        List<Participation> responses = participationRepository.findByActivity(activity);
        List<Participation> carryovers = responses.stream().filter(p -> p.claimedCarryoverDate() != null).toList();
        Set<UserDay> attended = responses.stream().filter(p -> p.getType() == ParticipationType.REGULAR)
                .map(p -> new UserDay(p.getUser().getId(), activity.getActivityDate())).collect(Collectors.toSet());

        Set<UserDay> days = new HashSet<>(attended);
        carryovers.forEach(p -> days.add(new UserDay(p.getUser().getId(), p.claimedCarryoverDate())));
        if (days.isEmpty()) {
            return;
        }
        Set<Long> userIds = days.stream().map(UserDay::userId).collect(Collectors.toSet());
        Set<LocalDate> dates = days.stream().map(UserDay::date).collect(Collectors.toSet());

        Set<UserDay> taken = new HashSet<>();
        for (Object[] row : participationRepository.findRegularDates(userIds, dates)) {
            taken.add(new UserDay((Long) row[0], (LocalDate) row[1]));
        }
        List<Participation> toRelease = new ArrayList<>();
        for (Participation p : participationRepository.findCarryoversHolding(userIds, dates)) {
            UserDay day = new UserDay(p.getUser().getId(), p.usedCarryoverDate());
            if (p.getActivity().getId().equals(activity.getId()) || !days.contains(day)) {
                continue;
            }
            if (p.getActivity().isCancelled() || attended.contains(day)) {
                toRelease.add(p);
            } else {
                taken.add(day);
            }
        }
        for (Participation p : carryovers) {
            if (taken.contains(new UserDay(p.getUser().getId(), p.claimedCarryoverDate()))) {
                toRelease.add(p);
            }
        }
        releaseAndFlush(toRelease);
        carryovers.stream()
                .filter(p -> !taken.contains(new UserDay(p.getUser().getId(), p.claimedCarryoverDate())))
                .forEach(Participation::reclaimCarryover);
    }

    /** 내려놓은 것을 먼저 DB에 써야 같은 날짜를 새로 쓸 때 유니크 제약에 막히지 않는다 */
    private void releaseAndFlush(List<Participation> carryovers) {
        if (carryovers.isEmpty()) {
            return;
        }
        carryovers.forEach(Participation::releaseCarryover);
        participationRepository.flush();
    }

    /** 활동의 응답. 복구된 활동에서 되살아나지 않은 이월은 뺀다 */
    private List<Participation> responsesOf(Activity activity) {
        return participationRepository.findByActivity(activity).stream().filter(p -> !p.isNotRevived()).toList();
    }

    // 이동 방법 (따로 or 같이)
    @Transactional
    public void updateTravelType(Long userId, Long activityId, TravelTypeRequest request) {
        User user = getUserForUpdate(userId);
        Activity activity = getActivity(activityId);

        Participation participation = participationRepository
                .findByActivityAndUser(activity, user)
                .filter(p -> !p.isNotRevived())
                .orElseThrow(() -> new BusinessException(
                        "NOT_PARTICIPATED", "참여 응답을 먼저 해주세요."
                ));

        TravelType travelType = TravelType.valueOf(request.getTravelType());
        participation.updateTravelType(travelType);
    }


    // 버튼 분기 판정
    private List<String> resolvedButtons(Long userId, Activity activity, boolean isMyGroup) {
        if (activity.getActivityType() == ActivityType.FREE) { // 자유 활동
            return List.of("FREE_ATTEND", "ABSENT"); // 버튼은 참여, 불참 밖에 없음
        }

        if (isMyGroup) {  // 본인 조 정규 활동일 때
            // 이월에 이미 쓴 날인지 확인 (자격이 빠진 날)
            LocalDate date = activity.getActivityDate();
            boolean carryoverOut = !participationRepository
                    .findUsedCarryoverDates(userId, date, date).isEmpty();
            if (carryoverOut) { // 이월 여부 판단
                return  List.of("CARRYOVER", "OTHER_GROUP"); // 이월할건지 타조참으로 할건지
            }
            return List.of("ATTEND", "ABSENT"); // 정규 참여
        }

        return List.of("CARRYOVER", "OTHER_GROUP"); // 본인 조 정규 활동이 아닌 경우 -> 이월 or 타조참
    }

    @Transactional
    public List<ParticipantResponse> getParticipants(Long activityId) {
        Activity activity = getActivity(activityId);
        List<Participation> participations = responsesOf(activity);
        DistinctNames names = DistinctNames.load(userRepository);

        return participations.stream()
                .filter(p -> p.getType() != ParticipationType.ABSENT)
                .sorted(Comparator.comparing(p ->
                        p.getTravelType() == TravelType.ALONE ? 1 : 0)) // Alone은 맨 아래 정렬
                .map(p -> ParticipantResponse.of(p, names))
                .toList();
    }



    // 공통 헬퍼
    private User getUser(Long userId) {
        return userRepository.findById(userId)
                .orElseThrow(() -> new BusinessException(
                        "RESOURCE_NOT_FOUND", "유저를 찾을 수 없습니다."
                ));
    }

    // 응답을 바꾸는 요청의 첫 조회. 같은 부원의 요청과 활동 복구가 차례로 처리된다
    private User getUserForUpdate(Long userId) {
        return userRepository.findByIdForUpdate(userId)
                .orElseThrow(() -> new BusinessException(
                        "RESOURCE_NOT_FOUND", "유저를 찾을 수 없습니다."
                ));
    }

    private Activity getActivity(Long activityId) {
        return activityRepository.findById(activityId)
                .orElseThrow(() -> new BusinessException(
                        "RESOURCE_NOT_FOUND", "활동을 찾을 수 없습니다."
                ));
    }
}
