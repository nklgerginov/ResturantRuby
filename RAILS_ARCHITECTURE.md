# 🔥 Огнище - Ruby on Rails Architecture Guide

## Stack Overview

| Layer | Technology | Purpose |
|-------|-----------|---------|
| Backend | Ruby on Rails 7.2 (API mode) | REST API + WebSockets |
| Frontend | Hotwire (Turbo + Stimulus) or React | Mobile-first SPA |
| Database | PostgreSQL | Orders, menu, users |
| Real-time | Action Cable | Live order notifications |
| Payments | Stripe | Card processing |
| Push Notifications | FCM (Firebase) + APNs | Order status alerts |
| Storage | AWS S3 / Cloudflare R2 | Menu images |
| Auth | Devise + JWT | Admin + Customer auth |
| Background Jobs | Sidekiq + Redis | Email/SMS/notifications |
| SMS | Twilio | Order confirmations |
| Hosting | Render / Fly.io / Heroku | Cloud deployment |

---

## Project Setup

```bash
rails new ognishte --database=postgresql --api
cd ognishte

# Gemfile additions:
gem 'devise'
gem 'devise-jwt'
gem 'stripe'
gem 'sidekiq'
gem 'redis'
gem 'twilio-ruby'
gem 'fcm'               # Firebase push notifications
gem 'image_processing'  # ActiveStorage variants
gem 'aws-sdk-s3'
gem 'rack-cors'
gem 'pagy'              # Pagination
```

---

## Database Schema

```ruby
# db/schema.rb (conceptual)

create_table :categories do |t|
  t.string  :name,       null: false
  t.string  :slug,       null: false, index: { unique: true }
  t.integer :position,   default: 0
  t.boolean :active,     default: true
  t.timestamps
end

create_table :menu_items do |t|
  t.references :category,     null: false, foreign_key: true
  t.string     :name,         null: false
  t.text       :description
  t.decimal    :price,        precision: 10, scale: 2, null: false
  t.boolean    :available,    default: true
  t.boolean    :popular,      default: false
  t.integer    :position,     default: 0
  t.timestamps
end

create_table :customers do |t|
  t.string   :name,        null: false
  t.string   :phone,       null: false
  t.string   :email
  t.string   :fcm_token    # for push notifications
  t.timestamps
end

create_table :orders do |t|
  t.references :customer,     foreign_key: true
  t.string     :status,       null: false, default: 'pending'
  # statuses: pending → confirmed → preparing → ready → delivering → delivered | cancelled
  t.string     :order_type,   null: false  # 'delivery' | 'pickup'
  t.decimal    :total,        precision: 10, scale: 2
  t.decimal    :delivery_fee, precision: 10, scale: 2, default: 0
  t.string     :address
  t.string     :floor
  t.string     :door_code
  t.text       :notes
  t.string     :payment_type  # 'card' | 'cash'
  t.string     :payment_status, default: 'unpaid'
  t.string     :stripe_payment_intent_id
  t.string     :order_number  # e.g. "ORD-2025-0042"
  t.timestamps
end

create_table :order_items do |t|
  t.references :order,       null: false, foreign_key: true
  t.references :menu_item,   null: false, foreign_key: true
  t.integer    :quantity,    null: false, default: 1
  t.decimal    :unit_price,  precision: 10, scale: 2, null: false
  t.text       :notes
  t.timestamps
end
```

---

## Key Models

```ruby
# app/models/order.rb
class Order < ApplicationRecord
  belongs_to :customer
  has_many   :order_items, dependent: :destroy
  has_many   :menu_items, through: :order_items

  STATUSES = %w[pending confirmed preparing ready delivering delivered cancelled].freeze

  validates :status, inclusion: { in: STATUSES }
  before_create :generate_order_number

  def total_amount
    order_items.sum { |oi| oi.unit_price * oi.quantity }
  end

  def notify_kitchen!
    # Broadcast to admin dashboard via Action Cable
    ActionCable.server.broadcast("kitchen_orders", {
      order: OrderSerializer.new(self).as_json,
      event: "new_order"
    })
    # Send push notification to kitchen tablet
    KitchenNotificationJob.perform_later(self)
  end

  private

  def generate_order_number
    self.order_number = "ORD-#{Time.current.strftime('%Y%m%d')}-#{SecureRandom.hex(3).upcase}"
  end
end
```

---

## Controllers

```ruby
# app/controllers/api/v1/orders_controller.rb
module Api::V1
  class OrdersController < ApplicationController
    def create
      @customer = Customer.find_or_create_by!(phone: order_params[:phone]) do |c|
        c.name = order_params[:name]
      end

      @order = @customer.orders.build(order_attributes)
      
      if @order.save
        # 1. Notify kitchen in real-time
        @order.notify_kitchen!
        
        # 2. Send SMS confirmation to customer
        SmsConfirmationJob.perform_later(@order.id)
        
        # 3. If card payment, create Stripe PaymentIntent
        if @order.payment_type == 'card'
          intent = Stripe::PaymentIntent.create(
            amount: (@order.total * 100).to_i,
            currency: 'bgn',
            metadata: { order_id: @order.id }
          )
          @order.update!(stripe_payment_intent_id: intent.id)
          render json: { order: @order, client_secret: intent.client_secret }, status: :created
        else
          render json: { order: @order }, status: :created
        end
      else
        render json: { errors: @order.errors }, status: :unprocessable_entity
      end
    end

    def update_status
      @order = Order.find(params[:id])
      @order.update!(status: params[:status])
      
      # Notify customer of status change
      CustomerNotificationJob.perform_later(@order.id, params[:status])
      
      ActionCable.server.broadcast("kitchen_orders", {
        order_id: @order.id, status: @order.status, event: "status_update"
      })
      
      render json: @order
    end
  end
end
```

---

## Action Cable — Real-time Kitchen Notifications

```ruby
# app/channels/kitchen_channel.rb
class KitchenChannel < ApplicationCable::Channel
  def subscribed
    # Kitchen tablet subscribes to this channel
    stream_from "kitchen_orders"
  end
end

# app/channels/order_tracking_channel.rb  
class OrderTrackingChannel < ApplicationCable::Channel
  def subscribed
    stream_from "order_#{params[:order_number]}"
  end
end
```

---

## Background Jobs

```ruby
# app/jobs/sms_confirmation_job.rb
class SmsConfirmationJob < ApplicationJob
  queue_as :notifications

  def perform(order_id)
    order = Order.find(order_id)
    TwilioService.send_sms(
      to: order.customer.phone,
      body: "✅ Поръчка #{order.order_number} е получена! Очаквайте доставка до 45 мин. — Огнище"
    )
  end
end

# app/jobs/kitchen_notification_job.rb  
class KitchenNotificationJob < ApplicationJob
  queue_as :notifications

  def perform(order_id)
    order = Order.find(order_id)
    # Push to kitchen display / tablet
    FcmService.send_to_kitchen(
      title: "🔔 Нова поръчка #{order.order_number}",
      body: "#{order.order_items.count} артикула · #{order.total} лв.",
      data: { order_id: order.id }
    )
  end
end
```

---

## Stripe Webhook (Payment Confirmation)

```ruby
# app/controllers/webhooks/stripe_controller.rb
module Webhooks
  class StripeController < ApplicationController
    skip_before_action :verify_authenticity_token

    def create
      event = Stripe::Webhook.construct_event(
        request.body.read,
        request.env['HTTP_STRIPE_SIGNATURE'],
        Rails.application.credentials.stripe[:webhook_secret]
      )

      case event.type
      when 'payment_intent.succeeded'
        order = Order.find_by!(stripe_payment_intent_id: event.data.object.id)
        order.update!(payment_status: 'paid')
        order.notify_kitchen!
      end

      render json: { received: true }
    end
  end
end
```

---

## Admin Dashboard

```ruby
# Simple admin panel routes
namespace :admin do
  resources :orders do
    member { patch :update_status }
  end
  resources :menu_items
  resources :categories
end
```

Admin features:
- Live order queue (Action Cable)
- Order status management (Kanban-style)
- Menu CRUD with image upload (ActiveStorage → S3)
- Revenue reports
- Customer list

---

## Progressive Web/Mobile App Strategy (Future)

Since the frontend is built as an API-first Rails backend:

| Phase | Platform | Tech |
|-------|---------|------|
| PWA now | Web (iOS + Android installable) | HTML + Service Worker |
| Phase 2 | React Native | Shared API, no code rewrite needed |
| Phase 3 | Native | Optional, if performance demands it |

PWA gives you:
- ✅ Install on home screen (iOS + Android)
- ✅ Push notifications
- ✅ Offline menu browsing
- ✅ App Store / Play Store submission possible via PWABuilder

---

## Environment Variables

```bash
# .env (never commit!)
DATABASE_URL=postgresql://...
REDIS_URL=redis://localhost:6379
STRIPE_SECRET_KEY=sk_live_...
STRIPE_WEBHOOK_SECRET=whsec_...
STRIPE_PUBLISHABLE_KEY=pk_live_...
TWILIO_ACCOUNT_SID=AC...
TWILIO_AUTH_TOKEN=...
TWILIO_PHONE_NUMBER=+359...
FCM_SERVER_KEY=...
AWS_ACCESS_KEY_ID=...
AWS_SECRET_ACCESS_KEY=...
AWS_BUCKET=ognishte-uploads
KITCHEN_FCM_TOKEN=...   # tablet device token
```

---

## Deployment (Render.com example)

```yaml
# render.yaml
services:
  - type: web
    name: ognishte-api
    env: ruby
    buildCommand: bundle install && rails db:migrate assets:precompile
    startCommand: bundle exec puma -C config/puma.rb
    envVars:
      - key: RAILS_ENV
        value: production
      - key: DATABASE_URL
        fromDatabase:
          name: ognishte-db
          property: connectionString

  - type: worker
    name: ognishte-sidekiq
    env: ruby
    startCommand: bundle exec sidekiq

databases:
  - name: ognishte-db
    databaseName: ognishte
    plan: starter
```

---

## Quick Start

```bash
git clone https://github.com/nklgerginov/Ognishte
bundle install
cp .env.example .env  # fill in credentials
rails db:create db:migrate db:seed
./bin/dev             # starts Rails + Sidekiq + CSS watcher
```

