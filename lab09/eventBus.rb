# frozen_string_literal: true

class EventBus
  def initialize
    @subscribers = Hash.new { |hash, key| hash[key] = [] }
    @filters = Hash.new { |hash, key| hash[key] = [] }
    @middlewares = []
    @error_handlers = []
    @next_id = 0
    @metrics = {
      published: 0,
      successful_calls: 0,
      errors: 0,
      rejected: 0
    }
  end

  # 1. Реєстрація обробника події (Block); повертає унікальний ID
  def subscribe(event, &block)
    raise ArgumentError, "Потрібно передати блок обробника" unless block_given?

    id = generate_id
    @subscribers[event] << { id: id, handler: block }
    id
  end

  # Видалення обробника за ID
  def unsubscribe(event, id)
    list = @subscribers[event]
    return false unless list

    initial_size = list.size
    list.reject! { |entry| entry[:id] == id }
    list.size < initial_size
  end

  # 2. Реєстрація middleware (Proc або Lambda)
  def use(middleware)
    raise ArgumentError, "Middleware має бути Proc або Lambda" unless middleware.is_a?(Proc)

    @middlewares << middleware
    self
  end

  # 3. Реєстрація фільтра події (Lambda)
  def add_filter(event, predicate)
    raise ArgumentError, "Фільтр має бути Lambda або Proc" unless predicate.is_a?(Proc)

    @filters[event] << predicate
    self
  end

  # 4. Реєстрація обробника помилок (Block)
  def on_error(&block)
    raise ArgumentError, "Потрібно передати блок обробника помилок" unless block_given?

    @error_handlers << block
    self
  end

  # 5. Замикання (Closure): обмежує кількість публікацій лімітом `limit`
  def create_rate_limiter(limit)
    raise ArgumentError, "Ліміт має бути невід'ємним цілим числом" unless limit.is_a?(Integer) && limit >= 0

    count = 0
    ->(_event, _payload) do
      return false if count >= limit

      count += 1
      true
    end
  end

  # Публікація події: middleware -> фільтри -> обробники
  def publish(event, payload = nil)
    @metrics[:published] += 1

    terminal_step = ->(current_payload) do
      unless filters_passed?(event, current_payload)
        @metrics[:rejected] += 1
        return :rejected
      end

      dispatch_to_subscribers(event, current_payload)
      :processed
    end

    pipeline = build_middleware_pipeline(terminal_step)
    pipeline.call(payload)
  end

  # 6. Статистика з використанням Enumerable
  def stats
    @metrics.transform_values { |value| [value].sum }
  end

  private

  def generate_id
    @next_id += 1
    "sub_#{@next_id}"
  end

  def filters_passed?(event, payload)
    @filters[event].all? { |predicate| predicate.call(payload) }
  end

  # Будує ланцюжок middleware у порядку реєстрації: m1 -> m2 -> ... -> terminal
  def build_middleware_pipeline(terminal_step)
    @middlewares.reverse_each.reduce(terminal_step) do |next_step, mw|
      ->(payload) { mw.call(payload, next_step) }
    end
  end

  def dispatch_to_subscribers(event, payload)
    # Копіюємо масив, щоб безпечно працювати навіть при відписці під час виконання
    @subscribers[event].dup.each do |entry|
      begin
        entry[:handler].call(payload)
        @metrics[:successful_calls] += 1
      rescue StandardError => err
        @metrics[:errors] += 1
        notify_error_handlers(event, err, entry[:id])
      end
    end
  end

  def notify_error_handlers(event, error, subscriber_id)
    @error_handlers.each do |err_handler|
      begin
        err_handler.call(event, error, subscriber_id)
      rescue StandardError
        # Запобігаємо падінню шини через помилку всередині самого error_handler
      end
    end
  end
end

# --- Приклад використання ---

bus = EventBus.new

# Обробник помилок (Block)
bus.on_error do |event, error, subscriber_id|
  puts "[ERROR] Подія: #{event} | Підписник: #{subscriber_id} | Помилка: #{error.class}: #{error.message}"
end

# Middleware (Proc / Lambda) зі збереженням порядку виконання
enrich_timestamp = ->(payload, next_handler) do
  enriched = payload.is_a?(Hash) ? payload.merge(processed_at: Time.now.utc.iso8601) : payload
  next_handler.call(enriched)
end

audit_logger = Proc.new do |payload, next_handler|
  puts "[MW] Дані перед обробкою: #{payload.inspect}"
  next_handler.call(payload)
end

bus.use(enrich_timestamp).use(audit_logger)

# Фільтр (Lambda): пропускаємо лише замовлення з позитивною сумою
bus.add_filter(:order_created, ->(data) { data.is_a?(Hash) && data[:amount].to_f > 0 })

# Замикання (Closure): ліміт у 2 успішні публікації
rate_limit_check = bus.create_rate_limiter(2)
bus.add_filter(:order_created, ->(data) { rate_limit_check.call(:order_created, data) })

# Підписники (Block)
id1 = bus.subscribe(:order_created) do |data|
  puts "[SUB 1] Збережено замовлення ##{data[:id]} на суму #{data[:amount]} (час: #{data[:processed_at]})"
end

id2 = bus.subscribe(:order_created) do |data|
  raise "Збій платіжного шлюзу" if data[:fail_payment]

  puts "[SUB 2] Надіслано лист клієнту #{data[:customer]}"
end

puts "=== Публікація 1 (валідна) ==="
bus.publish(:order_created, { id: 101, customer: "Олена", amount: 500, fail_payment: false })

puts "\n=== Публікація 2 (з помилкою у другому підписнику, але перший відпрацював) ==="
bus.publish(:order_created, { id: 102, customer: "Максим", amount: 900, fail_payment: true })

puts "\n=== Публікація 3 (відхилена фільтром rate_limiter) ==="
bus.publish(:order_created, { id: 103, customer: "Ірина", amount: 300, fail_payment: false })

puts "\n=== Відписка обробника #{id1} та публікація з від'ємною сумою ==="
bus.unsubscribe(:order_created, id1)
bus.publish(:order_created, { id: 104, customer: "Андрій", amount: -50, fail_payment: false })

puts "\n=== Статистика ==="
puts bus.stats.inspect
puts "ID другого підписника: #{id2}"