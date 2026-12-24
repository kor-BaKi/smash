package com.smash.api.duesround;

import com.smash.domain.activity.ActivitySchedule;
import com.smash.domain.group.DayOfWeek;
import com.smash.domain.group.TimeSlot;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;

import static org.assertj.core.api.Assertions.assertThat;

/** 회비 횟수와 금액은 요일 기준이다: 한 시간대만 켜져 있어도 그 요일을 센다 (보장 횟수의 시간대 기준과 다르다) */
class DuesWeekdayRuleTest extends DuesTestBase {

    private void wednesday(boolean slot13, boolean slot15) {
        scheduleRepository.save(ActivitySchedule.builder()
                .dayOfWeek(DayOfWeek.WED).timeSlot(TimeSlot.SLOT_13_15).isActive(slot13).build());
        scheduleRepository.save(ActivitySchedule.builder()
                .dayOfWeek(DayOfWeek.WED).timeSlot(TimeSlot.SLOT_15_17).isActive(slot15).build());
        group(DayOfWeek.WED, TimeSlot.SLOT_13_15);
        group(DayOfWeek.WED, TimeSlot.SLOT_15_17);
    }

    @Test
    @DisplayName("수요일 한 시간대만 켜져 있어도 미리보기와 만든 회차 모두 4회, 13,000원이고 두 조가 함께 나온다")
    void oneSlotOn_countsWeekday() {
        wednesday(true, false);

        var preview = roundService.preview("2026-11-02", "2026-11-27", null, null);
        novemberRound();

        assertThat(preview.getDays()).singleElement().satisfies(d -> {
            assertThat(d.getDayOfWeek()).isEqualTo(DayOfWeek.WED);
            assertThat(d.getSessionCount()).isEqualTo(4);
            assertThat(d.getAmount()).isEqualTo(13000);
            assertThat(d.getGroups()).hasSize(2);
        });
        assertThat(amountRepository.findAll()).singleElement().satisfies(a -> {
            assertThat(a.getSessionCount()).isEqualTo(4);
            assertThat(a.getAmount()).isEqualTo(13000);
        });
    }

    @Test
    @DisplayName("두 시간대 모두 꺼져 있으면 그 요일은 미리보기에 없다")
    void bothOff_excluded() {
        wednesday(false, false);

        assertThat(roundService.preview("2026-11-02", "2026-11-27", null, null).getDays()).isEmpty();
    }
}
