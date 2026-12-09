package com.smash.common.validation;

import jakarta.validation.Constraint;
import jakarta.validation.Payload;

import java.lang.annotation.Documented;
import java.lang.annotation.ElementType;
import java.lang.annotation.Retention;
import java.lang.annotation.RetentionPolicy;
import java.lang.annotation.Target;

/**
 * 비밀번호 규칙({@link PasswordPolicy}) 검사. 가입과 비밀번호 변경의 새 비밀번호 필드에 붙인다.
 *
 * null과 공백뿐인 값은 여기서 걸러 내지 않는다: 그 입력은 같은 필드의 {@code @NotBlank} 문구("비밀번호를 입력해주세요.")가 알린다
 * (두 검사가 한 번에 걸려 문구가 뒤섞이지 않게 한다).
 */
@Documented
@Constraint(validatedBy = PasswordPolicyValidator.class)
@Target({ElementType.FIELD, ElementType.PARAMETER})
@Retention(RetentionPolicy.RUNTIME)
public @interface ValidPassword {

    String message() default PasswordPolicy.MESSAGE;

    Class<?>[] groups() default {};

    Class<? extends Payload>[] payload() default {};
}
