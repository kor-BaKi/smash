package com.smash.api.duesround;

import lombok.Getter;
import lombok.Setter;

/** groupId가 없으면 전체 */
@Getter
@Setter
public class ReminderRequest {
    private Long groupId;
}
