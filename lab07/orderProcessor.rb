# frozen_string_literal: true

class OrderProcessor
  # Допоміжний метод для уникнення дублювання логіки розрахунку знижки
  def self.discount_by_multiplier(order, multiplier)
    updated_amount = (order[:amount] * multiplier).round(2)
    order.merge(amount: updated_amount)
  end

  # Три Lambda для системи знижок:
  # 1. 10% для замовлень понад 1000
  DISCOUNT_OVER_1000 = ->(order) do
    order[:amount] > 1000 ? discount_by_multiplier(order, 0.90) : order.dup
  end

  # 2. 5% для категорії books
  DISCOUNT_BOOKS = ->(order) do
    order[:category] == :books ? discount_by_multiplier(order, 0.95) : order.dup
  end

  # 3. 15% для категорії electronics
  DISCOUNT_ELECTRONICS = ->(order) do
    order[:category] == :electronics ? discount_by_multiplier(order, 0.85) : order.dup
  end

  # 1. Фільтрація замовлень за допомогою Block (&condition)
  def filter_orders(orders, &condition)
    raise ArgumentError, "Потрібно передати блок умови фільтрації" unless block_given?

    orders.select(&condition)
  end

  # 2. Застосування Lambda-правила до замовлення без зміни оригіналу
  def apply_discount(order, rule)
    raise ArgumentError, "Правило має бути Lambda або Proc" unless rule.is_a?(Proc)

    rule.call(order).dup
  end

  # 3. Обробка колекції замовлень за допомогою Proc
  def process_orders(orders, operation)
    raise ArgumentError, "Операція має бути об'єктом Proc" unless operation.is_a?(Proc)

    orders.map { |order| operation.call(order) }
  end

  # 4. Розрахунок статистики з використанням map, select, reduce
  def calculate_statistics(orders)
    total_count = orders.map { |order| order[:id] }.length

    paid_orders = orders.select { |order| order[:status] == :paid }
    paid_count = paid_orders.length

    paid_amounts = paid_orders.map { |order| order[:amount] }
    paid_total = paid_amounts.reduce(0.0) { |sum, amount| (sum + amount).round(2) }
    paid_average = paid_count.positive? ? (paid_total / paid_count).round(2) : 0.0

    {
      total_orders: total_count,
      paid_orders: paid_count,
      paid_total_amount: paid_total,
      paid_average_amount: paid_average
    }
  end
end

# --- Приклад використання ---

orders = [
  { id: 1, customer: "Олена Коваль", amount: 1500.0, status: :paid,      category: :electronics },
  { id: 2, customer: "Максим Бондар", amount: 600.0,  status: :paid,      category: :books },
  { id: 3, customer: "Ірина Ткач",   amount: 1200.0, status: :pending,   category: :clothing },
  { id: 4, customer: "Андрій Мельник", amount: 450.0, status: :cancelled, category: :books },
  { id: 5, customer: "Софія Шевчук", amount: 2200.0, status: :paid,      category: :electronics }
].freeze

processor = OrderProcessor.new

puts "=== 1. Фільтрація (Block): оплачені замовлення понад 1000 ==="
filtered = processor.filter_orders(orders) { |order| order[:status] == :paid && order[:amount] > 1000 }
filtered.each { |o| puts o.inspect }

puts "\n=== 2. Застосування знижок (Lambda) ==="
discounted_elec = processor.apply_discount(orders[0], OrderProcessor::DISCOUNT_ELECTRONICS)
discounted_books = processor.apply_discount(orders[1], OrderProcessor::DISCOUNT_BOOKS)
discounted_big = processor.apply_discount(orders[2], OrderProcessor::DISCOUNT_OVER_1000)

puts "Оригінал #1: #{orders[0][:amount]} -> Зі знижкою 15% (electronics): #{discounted_elec[:amount]}"
puts "Оригінал #2: #{orders[1][:amount]} -> Зі знижкою 5% (books): #{discounted_books[:amount]}"
puts "Оригінал #3: #{orders[2][:amount]} -> Зі знижкою 10% (>1000): #{discounted_big[:amount]}"

puts "\n=== 3. Обробка замовлень (Proc) ==="
format_summary = Proc.new do |order|
  "Замовлення ##{order[:id]} | #{order[:customer]} | #{order[:category]} | #{order[:amount]} грн [#{order[:status]}]"
end

summaries = processor.process_orders(orders, format_summary)
summaries.each { |line| puts line }

puts "\n=== 4. Статистика (map, select, reduce) ==="
stats = processor.calculate_statistics(orders)
puts "Усього замовлень: #{stats[:total_orders]}"
puts "Оплачених замовлень: #{stats[:paid_orders]}"
puts "Загальна сума оплачених: #{stats[:paid_total_amount]} грн"
puts "Середня вартість оплаченого: #{stats[:paid_average_amount]} грн"

puts "\n=== Перевірка незмінності початкових даних ==="
puts "Кількість початкових замовлень: #{orders.length}, сума першого: #{orders.first[:amount]}"