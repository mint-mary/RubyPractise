# frozen_string_literal: true

class UserValidator
  # 1. Базовий набір Lambda для перевірки полів
  # Кожна Lambda повертає рядок помилки або nil, якщо значення валідне
  NAME_VALIDATOR = ->(value) do
    if !value.is_a?(String) || value.strip.length < 3 || value.strip.length > 30
      "Ім'я повинно бути рядком від 3 до 30 символів"
    end
  end

  AGE_VALIDATOR = ->(value) do
    unless value.is_a?(Integer) && !value.is_a?(Float) && value >= 18 && value <= 100
      "Вік повинен бути цілим числом від 18 до 100"
    end
  end

  EMAIL_VALIDATOR = ->(value) do
    unless value.is_a?(String) && value.match?(/\A[^@\s]+@[^@\s]+\.[^@\s]+\z/)
      "Некоректний email"
    end
  end

  PASSWORD_VALIDATOR = ->(value) do
    errors = []
    errors << "Пароль повинен містити мінімум 8 символів" if !value.is_a?(String) || value.length < 8
    errors << "Пароль повинен містити хоча б одну цифру" unless value.is_a?(String) && value.match?(/\d/)
    errors << "Пароль повинен містити хоча б одну велику літеру" unless value.is_a?(String) && value.match?(/[A-ZА-ЯІЇЄҐ]/)
    errors.empty? ? nil : errors
  end

  # Proc для форматування звіту про помилки користувача (демонстрація використання Proc)
  FORMAT_REPORT_PROC = Proc.new do |user, errors_by_field|
    has_errors = errors_by_field.values.any? { |errs| !errs.empty? }
    header = "Користувач ##{user[:id]} (#{user[:name].inspect}): #{has_errors ? 'ЗНАЙДЕНО ПОМИЛКИ' : 'ВАЛІДНИЙ'}"

    details = errors_by_field.flat_map do |field, errs|
      errs.map { |msg| "  - [#{field}]: #{msg}" }
    end

    ([header] + details).join("\n")
  end

  # 3. Власне правило через замикання (Closure), яке зберігає `length`
  def create_min_length_validator(length)
    raise ArgumentError, "Довжина має бути невід'ємним цілим числом" unless length.is_a?(Integer) && length >= 0

    ->(value) do
      unless value.is_a?(String) && value.length >= length
        "Мінімальна довжина поля — #{length} символів"
      end
    end
  end

  # 2. Універсальний валідатор: перевіряє всі Lambda-правила без зупинки на першій помилці
  def validate(value, rules)
    return [] if rules.nil? || rules.empty?

    rules.each_with_object([]) do |rule, errors|
      result = rule.call(value)
      case result
      when String
        errors << result unless result.empty?
      when Array
        errors.concat(result.compact)
      end
    end
  end

  # 4 & 6. Валідація користувача з підтримкою умовної валідації
  # `conditional_rules` — масив пар [condition_lambda, { field: [rules] }]
  def validate_user(user, validators, conditional_rules: [])
    safe_user = user.dup
    result = {}

    validators.each do |field, rules|
      result[field] = validate(safe_user[field], rules)
    end

    conditional_rules.each do |condition, extra_validators|
      next unless condition.call(safe_user)

      extra_validators.each do |field, rules|
        result[field] ||= []
        result[field].concat(validate(safe_user[field], rules))
      end
    end

    result
  end

  # 5. Передача кожного користувача у блок
  def process_users(users)
    raise ArgumentError, "Потрібно передати блок обробки" unless block_given?

    users.each do |user|
      yield(user.dup)
    end
  end
end

# --- Приклад використання ---

min_nickname_validator = UserValidator.new.create_min_length_validator(5)

base_validators = {
  name:     [UserValidator::NAME_VALIDATOR],
  age:      [UserValidator::AGE_VALIDATOR],
  email:    [UserValidator::EMAIL_VALIDATOR],
  password: [UserValidator::PASSWORD_VALIDATOR],
  nickname: [min_nickname_validator]
}

# Умовне правило: якщо вік менше 21 року — поле :parent_email обов'язкове та має бути валідним email
under_21_condition = ->(u) { u[:age].is_a?(Integer) && u[:age] < 21 }
conditional_rules = [
  [
    under_21_condition,
    {
      parent_email: [
        ->(val) { (val.nil? || val.to_s.strip.empty?) ? "Поле parent_email обов'язкове для користувачів віком до 21 року" : nil },
        UserValidator::EMAIL_VALIDATOR
      ]
    }
  ]
]

users = [
  {
    id: 1,
    name: "Олена",
    age: 19,
    email: "olena@example.com",
    password: "Secret1Password",
    nickname: "olena_k",
    parent_email: nil
  },
  {
    id: 2,
    name: "Ал",
    age: 16,
    email: "bad-email",
    password: "weak",
    nickname: "al",
    parent_email: "not-an-email"
  },
  {
    id: 3,
    name: "Максим Бондар",
    age: 28,
    email: "maksym@example.com",
    password: "StrongPass99",
    nickname: "maks_b"
  }
].freeze

validator = UserValidator.new

puts "=== Результати перевірки всіх користувачів ==="
validator.process_users(users) do |user|
  errors = validator.validate_user(user, base_validators, conditional_rules: conditional_rules)
  puts UserValidator::FORMAT_REPORT_PROC.call(user, errors)
  puts "-" * 50
end

puts "=== Перевірка незмінності початкових даних ==="
puts "Кількість користувачів: #{users.length}, parent_email першого: #{users.first[:parent_email].inspect}"