require 'sinatra/cors'
require 'sinatra'
require 'active_record'
require 'sqlite3'
require 'json'
require 'securerandom'
require 'bigdecimal'
require 'bigdecimal/util'

set :bind, '0.0.0.0'
set :port, 3000
set :server, 'puma'
set :kitchen_connections, []
set :allow_origin, "*"
set :allow_methods, "GET,HEAD,POST,PATCH,DELETE,OPTIONS"
set :allow_headers, "content-type,if-modified-since,accept,access-control-allow-origin"
set :expose_headers, "location,link"

set :order_connections, Hash.new { |h, k| h[k] = [] }

# Establish DB connection
DB_DIR = File.join(__dir__, 'db')
Dir.mkdir(DB_DIR) unless Dir.exist?(DB_DIR)
ActiveRecord::Base.establish_connection(
  adapter: 'sqlite3',
  database: File.join(DB_DIR, 'development.sqlite3')
)

# Define Schema
ActiveRecord::Schema.define do
  unless table_exists?(:categories)
    create_table :categories do |t|
      t.string :name
      t.string :slug
      t.integer :position, default: 0
      t.boolean :active, default: true
    end
  end

  unless table_exists?(:menu_items)
    create_table :menu_items do |t|
      t.integer :category_id
      t.string :name
      t.string :emoji
      t.text :desc
      t.decimal :price, precision: 10, scale: 2
      t.boolean :available, default: true
      t.boolean :popular, default: false
    end
  end

  unless table_exists?(:orders)
    create_table :orders do |t|
      t.string :customer_name
      t.string :customer_phone
      t.string :delivery_type
      t.string :address
      t.string :door_code
      t.string :floor
      t.text :notes
      t.string :payment_type
      t.string :order_number
      t.string :status, default: 'pending'
      t.decimal :total, precision: 10, scale: 2
      t.timestamps
    end
  end

  unless table_exists?(:order_items)
    create_table :order_items do |t|
      t.integer :order_id
      t.integer :menu_item_id
      t.integer :qty
      t.decimal :price, precision: 10, scale: 2
    end
  end
end

class Category < ActiveRecord::Base
  has_many :menu_items
end

class MenuItem < ActiveRecord::Base
  belongs_to :category
end

ORDER_STATUSES = %w[pending confirmed preparing ready delivering delivered cancelled].freeze

class Order < ActiveRecord::Base
  has_many :order_items
  before_create :generate_order_number

  def generate_order_number
    self.order_number = "ORD-#{Time.now.strftime('%Y%m%d')}-#{SecureRandom.hex(3).upcase}"
  end
end

class OrderItem < ActiveRecord::Base
  belongs_to :order
  belongs_to :menu_item
end

# ─── HELPERS ──────────────────────────────────────────────────────────────────
helpers do
  def json_error(status, error:, message: nil, details: nil)
    payload = { error: error }
    payload[:message] = message if message
    payload[:details] = details if details
    halt status, payload.to_json
  end

  def parse_json_body
    raw = request.body.read.to_s
    return {} if raw.strip.empty?
    JSON.parse(raw)
  rescue JSON::ParserError
    json_error(400, error: 'invalid_json', message: 'Invalid JSON payload')
  end

  def cors_headers!
    headers(
      'Access-Control-Allow-Origin' => '*',
      'Access-Control-Allow-Methods' => 'GET,HEAD,POST,PATCH,DELETE,OPTIONS',
      'Access-Control-Allow-Headers' => 'Content-Type,Accept,If-Modified-Since',
      'Access-Control-Expose-Headers' => 'Location,Link'
    )
  end

  def start_sse_heartbeat(out, interval_seconds: 20)
    Thread.new do
      next_at = Process.clock_gettime(Process::CLOCK_MONOTONIC) + interval_seconds
      until out.closed?
        begin
          out << ": heartbeat\n\n"
        rescue
          break
        end

        loop do
          now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
          break if now >= next_at
          sleep([next_at - now, 1].min)
        end

        next_at += interval_seconds
      end
    end
  end
end

# ─── CORS / OPTIONS ───────────────────────────────────────────────────────────
before do
  cors_headers!
end

options '*' do
  cors_headers!
  status 204
end

# Seed
if Category.count == 0
  cats = [
    { slug: 'salata', name: 'Салати', position: 1 },
    { slug: 'soup', name: 'Супи', position: 2 },
    { slug: 'main', name: 'Основно', position: 3 },
    { slug: 'skara', name: 'Скара', position: 4 },
    { slug: 'dessert', name: 'Десерти', position: 5 },
    { slug: 'drink', name: 'Напитки', position: 6 }
  ]
  cats.each { |c| Category.create!(c) }

  items = [
    { cat: 'salata', emoji: '🥗', name: 'Шопска салата', desc: 'Домати, краставица, чушка, лук, сирене, магданоз', price: 8.50, popular: true },
    { cat: 'salata', emoji: '🥙', name: 'Гръцка салата', desc: 'Домати, маслини, краставица, фета, зехтин', price: 9.50, popular: false },
    { cat: 'salata', emoji: '🥬', name: 'Зелена салата', desc: 'Микс листа, авокадо, орехи, балсамов дресинг', price: 8.00, popular: false },
    { cat: 'soup', emoji: '🍲', name: 'Боб чорба', desc: 'Домашно приготвена с пушена шунка и зеленчуци', price: 7.00, popular: true },
    { cat: 'soup', emoji: '🥣', name: 'Пилешка супа', desc: 'Пресен кокошкин бульон, ориз, зеленчуци', price: 6.50, popular: false },
    { cat: 'soup', emoji: '🫕', name: 'Таратор', desc: 'Кисело мляко, краставица, орехи, копър, чесън', price: 5.50, popular: false },
    { cat: 'main', emoji: '🫀', name: 'Мусака', desc: 'Традиционна с телешко, картофи и бешамел', price: 14.00, popular: true },
    { cat: 'main', emoji: '🍗', name: 'Пиле с гъби', desc: 'Пилешко филе, горски гъби, сметана, ориз', price: 13.50, popular: false },
    { cat: 'main', emoji: '🐟', name: 'Сьомга на фурна', desc: 'Норвежка сьомга, лимон, билки, варени картофи', price: 18.00, popular: true },
    { cat: 'skara', emoji: '🥩', name: 'Каренаде', desc: '250г телешко, гарнитура и сос по избор', price: 22.00, popular: true },
    { cat: 'skara', emoji: '🍖', name: 'Кебапче (3 бр.)', desc: 'Традиционно наденичка с хляб и лютеница', price: 9.00, popular: true },
    { cat: 'skara', emoji: '🐔', name: 'Пилешки бутчета (2 бр.)', desc: 'Мариновани с билки, печени на жив огън', price: 15.00, popular: false },
    { cat: 'dessert', emoji: '🍮', name: 'Крем карамел', desc: 'Домашна рецепта, ванилов сос', price: 5.50, popular: true },
    { cat: 'dessert', emoji: '🍰', name: 'Шоколадова торта', desc: 'Бишкоти, шоколад, ром, крем', price: 6.50, popular: false },
    { cat: 'dessert', emoji: '🍩', name: 'Баница с мед', desc: 'Пресна фурнова баница с орехи и цветен мед', price: 4.00, popular: false },
    { cat: 'drink', emoji: '🥤', name: 'Домашна лимонада', desc: 'Прясно изцеден лимон, мента, джинджифил', price: 4.50, popular: false },
    { cat: 'drink', emoji: '☕', name: 'Турско кафе', desc: 'Приготвено на пясък, по традиционен начин', price: 2.50, popular: false },
    { cat: 'drink', emoji: '🧃', name: 'Прясно изцеден сок', desc: 'Портокал, ябълка или морков — по избор', price: 4.00, popular: false }
  ]
  items.each do |i|
    c = Category.find_by(slug: i[:cat])
    MenuItem.create!(
      category_id: c.id,
      name: i[:name],
      emoji: i[:emoji],
      desc: i[:desc],
      price: i[:price],
      popular: i[:popular]
    )
  end
end

before '/api/*' do
  next if request.path_info == '/api/v1/stream' || request.path_info == '/api/v1/kitchen/stream' || request.path_info.start_with?('/api/v1/orders/')
  content_type :json
end

error ActiveRecord::RecordNotFound do
  content_type :json
  status 404
  { error: 'not_found', message: 'Resource not found' }.to_json
end

error do
  content_type :json
  status 500
  { error: "internal_server_error" }.to_json
end

get '/' do
  redirect '/home'
end

get '/home' do
  content_type :html
  send_file File.join(__dir__, '..', 'restaurant_site.html')
end

get '/admin' do
  content_type :html
  send_file File.join(__dir__, '..', 'admin.html')
end

get '/favicon.ico' do
  status 204
end

get '/api/v1/categories' do
  Category.all.order(:position).to_json
end

get '/api/v1/menu_items' do
  items = MenuItem.all
  if params[:category_slug] && params[:category_slug] != 'all'
    c = Category.find_by(slug: params[:category_slug])
    items = items.where(category_id: c.id) if c
  end
  # map it back to shape html expects
  items.map do |i|
    { id: i.id, cat: Category.find(i.category_id).slug, name: i.name, emoji: i.emoji, desc: i.desc, price: i.price.to_f, popular: i.popular }
  end.to_json
end

post '/api/v1/orders' do
  data = parse_json_body

  items = data['items']
  json_error(400, error: 'validation_error', message: 'Cart is empty') unless items.is_a?(Array) && items.any?

  customer_name = data['customer_name'].to_s.strip
  customer_phone = data['customer_phone'].to_s.strip
  json_error(400, error: 'validation_error', message: 'Customer name and phone are required') if customer_name.empty? || customer_phone.empty?

  delivery_type = data['delivery_type'].to_s.strip
  delivery_type = 'delivery' if delivery_type.empty?
  json_error(400, error: 'validation_error', message: 'Delivery type must be delivery or pickup') unless %w[delivery pickup].include?(delivery_type)

  address = data['address'].to_s.strip
  json_error(400, error: 'validation_error', message: 'Delivery address is required') if delivery_type == 'delivery' && address.empty?

  payment_type = data['payment_type'].to_s.strip
  payment_type = 'cash' if payment_type.empty?
  json_error(400, error: 'validation_error', message: 'Payment type must be card or cash') unless %w[card cash].include?(payment_type)

  normalized_items = items.map do |it|
    {
      'id' => it.is_a?(Hash) ? it['id'] : nil,
      'qty' => it.is_a?(Hash) ? it['qty'] : nil
    }
  end

  ids = normalized_items.map { |i| i['id'].to_i }.uniq
  menu_items = MenuItem.where(id: ids).to_a.index_by(&:id)

  line_items = []
  computed_total = BigDecimal('0')
  normalized_items.each do |it|
    mi = menu_items[it['id'].to_i]
    json_error(400, error: 'validation_error', message: "Unknown menu item id #{it['id']}") unless mi

    qty = it['qty'].to_i
    json_error(400, error: 'validation_error', message: 'Quantity must be >= 1') if qty < 1
    json_error(400, error: 'validation_error', message: 'Quantity too large') if qty > 50

    unit_price = mi.price.to_d
    computed_total += unit_price * qty
    line_items << { menu_item: mi, qty: qty, unit_price: unit_price }
  end

  door_code = data['door_code'].to_s.strip
  door_code = nil if door_code.empty?
  floor = data['floor'].to_s.strip
  floor = nil if floor.empty?
  # Mock background job for SMS/FCM
  notes = data['notes'].to_s.strip
  notes = nil if notes.empty?

  order = nil
  ActiveRecord::Base.transaction do
    order = Order.create!(
      customer_name: customer_name,
      customer_phone: customer_phone,
      delivery_type: delivery_type,
      address: address.empty? ? nil : address,
      door_code: door_code,
      floor: floor,
      notes: notes,
      payment_type: payment_type,
      total: computed_total
    )

    line_items.each do |li|
      OrderItem.create!(
        order_id: order.id,
        menu_item_id: li[:menu_item].id,
        qty: li[:qty],
        price: li[:unit_price]
      )
    end
  end

  event_payload = { action: 'new_order', order: order.as_json, items: OrderItem.where(order_id: order.id).map(&:as_json) }
  settings.kitchen_connections.each do |out|
    begin
      out << "data: #{event_payload.to_json}\n\n"
    rescue
    end
  end
  settings.order_connections[order.id].each do |out|
    begin
      out << "data: #{event_payload.to_json}\n\n"
    rescue
    end
  end

  Thread.new do
    sleep 1
    puts "[Background Job] Sent SMS to #{order.customer_phone} for order #{order.order_number}"
    puts "[Background Job] Sent FCM push to kitchen dashboard"
  end

  client_secret = payment_type == 'card' ? "pi_#{SecureRandom.hex(12)}_secret_#{SecureRandom.hex(12)}" : nil

  { order_id: order.id, order_number: order.order_number, status: order.status, total: order.total.to_f, client_secret: client_secret }.to_json
end

# ─── REALTIME ─────────────────────────────────────────────────────────────────
get '/api/v1/stream' do
  content_type 'text/event-stream'
  headers 'Cache-Control' => 'no-cache', 'Connection' => 'keep-alive'
  stream :keep_open do |out|
    settings.kitchen_connections << out

    start_sse_heartbeat(out)

    out.callback { settings.kitchen_connections.delete(out) }
  end
end

# Alias to match `dev_plan.md`
get '/api/v1/kitchen/stream' do
  content_type 'text/event-stream'
  headers 'Cache-Control' => 'no-cache', 'Connection' => 'keep-alive'
  stream :keep_open do |out|
    settings.kitchen_connections << out

    start_sse_heartbeat(out)

    out.callback { settings.kitchen_connections.delete(out) }
  end
end

get '/api/v1/orders/:id/stream' do
  order_id = params[:id].to_i
  content_type 'text/event-stream'
  headers 'Cache-Control' => 'no-cache', 'Connection' => 'keep-alive'
  stream :keep_open do |out|
    settings.order_connections[order_id] << out

    start_sse_heartbeat(out)

    out.callback { settings.order_connections[order_id].delete(out) }
  end
end

# ─── ADMIN ────────────────────────────────────────────────────────────────────
get '/api/v1/admin/orders' do
  orders = Order.all.order(created_at: :desc).map do |o|
    items = OrderItem.where(order_id: o.id).map do |oi|
      mi = MenuItem.find(oi.menu_item_id)
      { name: mi.name, qty: oi.qty, emoji: mi.emoji }
    end
    {
      id: o.id,
      order_number: o.order_number,
      customer_name: o.customer_name,
      customer_phone: o.customer_phone,
      delivery_type: o.delivery_type,
      address: o.address,
      door_code: o.door_code,
      floor: o.floor,
      notes: o.notes,
      payment_type: o.payment_type,
      total: o.total.to_f,
      status: o.status,
      created_at: o.created_at,
      items: items
    }
  end
  orders.to_json
end

patch '/api/v1/admin/orders/:id/status' do
  data = parse_json_body
  order = Order.find(params[:id])
  new_status = data['status'].to_s.strip.downcase
  json_error(400, error: 'validation_error', message: 'Status is required') if new_status.empty?
  json_error(400, error: 'validation_error', message: "Status must be one of: #{ORDER_STATUSES.join(', ')}") unless ORDER_STATUSES.include?(new_status)
  order.update!(status: new_status)

  event_payload = { action: 'status_update', order_id: order.id, order_number: order.order_number, status: order.status }
  settings.kitchen_connections.each do |out|
    begin
      out << "data: #{event_payload.to_json}\n\n"
    rescue
    end
  end
  settings.order_connections[order.id].each do |out|
    begin
      out << "data: #{event_payload.to_json}\n\n"
    rescue
    end
  end

  Thread.new do
    sleep 0.5
    puts "[Background Job] Customer notified that order #{order.order_number} is now '#{order.status}'"
  end

  { success: true, status: order.status }.to_json
end

# ─── ADMIN MENU CRUD ────────────────────────────────────────────────────────
get '/api/v1/admin/menu_items' do
  MenuItem.all.order(:category_id, :name).map do |i|
    { id: i.id, category_id: i.category_id, name: i.name, emoji: i.emoji, desc: i.desc, price: i.price.to_f, popular: i.popular }
  end.to_json
end

post '/api/v1/admin/menu_items' do
  data = parse_json_body
  json_error(400, error: 'validation_error', message: 'name is required') if data['name'].to_s.strip.empty?
  json_error(400, error: 'validation_error', message: 'category_id is required') if data['category_id'].nil? || data['category_id'].to_s.strip.empty?
  json_error(400, error: 'validation_error', message: 'price is required') if data['price'].nil?
  price = data['price'].is_a?(Numeric) ? data['price'] : data['price'].to_s.to_f
  json_error(400, error: 'validation_error', message: 'price must be >= 0') if price < 0
  json_error(404, error: 'not_found', message: 'Category not found') unless Category.exists?(data['category_id'].to_i)
  item = MenuItem.create!(
    category_id: data['category_id'].to_i,
    name: data['name'].to_s.strip,
    emoji: data['emoji'].to_s.strip.empty? ? '🍽️' : data['emoji'].to_s.strip,
    desc: data['desc'].to_s.strip.presence,
    price: price,
    popular: data['popular'] == true || data['popular'] == 'true'
  )
  content_type :json
  status 201
  item.to_json
end

patch '/api/v1/admin/menu_items/:id' do
  data = parse_json_body
  item = MenuItem.find(params[:id])
  attrs = {}
  attrs[:category_id] = data['category_id'].to_i if data.key?('category_id')
  attrs[:name] = data['name'].to_s.strip if data.key?('name')
  attrs[:emoji] = data['emoji'].to_s.strip if data.key?('emoji')
  attrs[:desc] = data['desc'].to_s.strip.presence if data.key?('desc')
  attrs[:price] = data['price'].is_a?(Numeric) ? data['price'] : data['price'].to_s.to_f if data.key?('price')
  attrs[:popular] = data['popular'] == true || data['popular'] == 'true' if data.key?('popular')
  json_error(400, error: 'validation_error', message: 'No attributes provided') if attrs.empty?
  json_error(400, error: 'validation_error', message: 'price must be >= 0') if attrs.key?(:price) && attrs[:price] < 0
  json_error(404, error: 'not_found', message: 'Category not found') if attrs.key?(:category_id) && !Category.exists?(attrs[:category_id])
  item.update!(attrs)
  item.to_json
end

delete '/api/v1/admin/menu_items/:id' do
  MenuItem.find(params[:id]).destroy
  status 200
  { success: true }.to_json
end
