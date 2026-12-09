package com.smash.common.validation;

import jakarta.validation.ConstraintValidator;
import jakarta.validation.ConstraintValidatorContext;

public class PasswordPolicyValidator implements ConstraintValidator<ValidPassword, String> {

    @Override
    public boolean isValid(String value, ConstraintValidatorContext context) {
        // 비어 있는 입력은 @NotBlank가 알린다
        if (value == null || value.isBlank()) return true;
        return PasswordPolicy.isSatisfiedBy(value);
    }
}
