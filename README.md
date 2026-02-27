# Ognishte (Огнище) - Ruby Restaurant System

<img width="1887" height="481" alt="image" src="https://github.com/user-attachments/assets/6db1fe81-9cbd-4f32-9a51-92d5acbb19b3" />

A lightweight, high-performance Ruby application handling the backend operations for the "Ognishte" restaurant.

## Architecture Strategy

I used **Sinatra** as the router and **ActiveRecord** as the ORM, interacting with the dev **SQLite3** database structure. This provides the exact same REST API boundary the frontend naturally expects.

### Tech Stack
- **Ruby**: 3.4.x
- **Web Framework**: Sinatra
- **Server**: Puma
- **Database**: SQLite3 via ActiveRecord
- **Real-Time**: HTTP Server-Sent Events (SSE) stream
- **Frontend**: Vanilla JS (ES6) + CSS interfacing via `fetch()`

## Features Implemented for Dev env
- **Menu API**: Pulls dynamically from the DB with nested categories.
- **Cart & Ordering API**: JSON-based request bodies properly structured, storing atomic entries for Customer Info, Delivery parameters, and Order Items.
- **Live Background Jobs**: Replaces heavy Redis/Sidekiq with detached `Thread.new` executions to mock asynchronous FCM Pushes and Twilio SMS processing.
- **Live SSE Updates**: Replaces complex ActionCable websockets with raw standard HTML5 Server-Sent Events (`/api/v1/stream`) for kitchen notifications.
- **Admin Dashboard**: `admin.html` connects via SSE, acting as an live kitchen station to track order times and manually trigger workflow transitions (`pending` -> `confirmed` -> `preparing` -> `delivering` -> `delivered`).
- **Payment Hooks**: Evaluates `payment_type`. Will mock generate theoretical Stripe `client_secrets` or proceed cleanly on Cash on Delivery natively.

## Running the Application Locally

1. **Start the API Server**
   ```bash
   cd ognishte
   ruby app.rb
   ```
   *The database handles establishing itself and seeded default items locally upon immediate runtime! The server binds securely to `http://localhost:3000`.*

2. **Access the Apps**
   The Sinatra server now serves the static files directly:
   - **Customer App**: `http://localhost:3000/home` (Optimized for Mobile)
   - **Kitchen Dashboard**: `http://localhost:3000/admin` (Live SSE updates)

## Progressive Web App & Mobile Features
The application is built with a **Mobile-First** priority:
- **Haptic Feedback**: Tactile vibration when adding items to cart.
- **Pull-to-Refresh Disabled**: Custom CSS prevents browser-standard overscroll for a native-app feel.
- **Smart Scrolling**: Automatically focuses confirmation details on small screens.
- **Zero Zoom**: Inputs are sized to prevent frustrating iOS browser auto-zoom.

## Deployment Strategy
Because the system is a standard Ruby (`Rack`) application, you can run it locally and in production using Bundler and Puma.

### Local development
1. Install Ruby (3.2+ recommended) and Bundler.
2. From the `ognishte` directory, install dependencies:
   ```bash
   cd ognishte
   bundle install
   ```
3. Start the server (development):
   ```bash
   bundle exec ruby app.rb
   # or
   bundle exec rackup -p 3000
   ```
4. Open the apps:
   - Customer app: `http://localhost:3000/home`
   - Kitchen dashboard: `http://localhost:3000/admin`

### Production (example)
1. Create a generic Linux VPS instance (Render, Fly.io, DigitalOcean, etc.).
2. Install system dependencies (Ruby, Bundler, SQLite3 or your target DB).
3. Configure environment variables (for replacing mock services later), e.g.:
   - `RACK_ENV=production`
   - `PORT=3000`
   - any future Twilio / Stripe / Firebase credentials
4. Deploy the code and install gems:
   ```bash
   bundle config set --local path vendor/bundle
   bundle install --deployment
   ```
5. Run Puma behind a reverse proxy such as Nginx:
   ```bash
   bundle exec puma -C config/puma.rb 2>&1
   ```
6. Make sure the `ognishte/db` directory is on persistent storage (or point `ActiveRecord::Base.establish_connection` at your production database).

### Screenshots
<table>
  <tr>
    <td><img src="https://github.com/user-attachments/assets/46c7acf4-467f-4e6b-adfd-336a40a4e4af" width="200" alt="image" /></td>
    <td><img src="https://github.com/user-attachments/assets/68af1657-6e7a-4586-b555-7f20a9f4049b" width="200" alt="image" /></td>
    <td><img src="https://github.com/user-attachments/assets/bb9b1207-000d-44b0-bdd0-4a995ea3c97d" width="200" alt="image" /></td>
    <td><img src="https://github.com/user-attachments/assets/c289d047-dca2-4337-90dd-81a839635422" width="200" alt="image" /></td>
  </tr>
  <tr>
    <td><img src="https://github.com/user-attachments/assets/e7d5492d-feec-4817-8d94-493235cb57ee" width="200" alt="image" /></td>
    <td><img src="https://github.com/user-attachments/assets/80352d9e-1dea-4e5c-94d0-67e2d98dac06" width="200" alt="image" /></td>
    <td><img src="https://github.com/user-attachments/assets/84b2c989-219f-4c6a-a955-36d36be8ddf4" width="200" alt="image" /></td>
    <td><img src="https://github.com/user-attachments/assets/432950fe-c6bc-4a2a-8a64-6af90b7e1409" width="200" alt="image" /></td>
  </tr>
</table>

