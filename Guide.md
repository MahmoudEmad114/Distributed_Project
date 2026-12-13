# Distributed Hash Cracker – Multi-Device Setup

## 1. Requirements

Before starting, make sure:

- All laptops are connected to the **same Wi-Fi network or LAN**.
- Java JDK is installed on every laptop.
- The project is available on every laptop.
- The Coordinator laptop can communicate with the Worker laptops.

Check Java installation:

```powershell
java -version
javac -version
```

---

## 2. Coordinator Setup (Main Laptop)

The Coordinator is responsible for:
- Managing the keyspace.
- Distributing chunks to connected workers.
- Tracking worker status and progress.
- Collecting results and broadcasting ABORT when a password is found.

### Step 1: Get the Coordinator IP Address

On the main laptop, open PowerShell:

```powershell
ipconfig
```

Find the IPv4 Address under the active Wi-Fi or Ethernet adapter.

Example:

```text
192.168.1.4
```

**Important:** Use the actual IPv4 address of the Coordinator laptop, not the WSL virtual adapter address.

### Step 2: Compile the Project

Open PowerShell inside the project directory:

```powershell
Get-ChildItem -Recurse src -Filter *.java |
ForEach-Object { $_.FullName } |
Set-Content sources.txt

javac -d bin (Get-Content sources.txt)
```

### Step 3: Allow Firewall Connections

Run PowerShell as Administrator:

```powershell
New-NetFirewallRule `
  -DisplayName "HashCracker Coordinator" `
  -Direction Inbound `
  -Protocol TCP `
  -LocalPort 5000 `
  -Action Allow
```

For the dashboard:

```powershell
New-NetFirewallRule `
  -DisplayName "HashCracker Dashboard" `
  -Direction Inbound `
  -Protocol TCP `
  -LocalPort 8081 `
  -Action Allow
```

### Step 4: Start the Coordinator

```powershell
java -cp bin hashcracker.coordinator.Coordinator HASH 7 5000 8081
```

Replace `HASH` with the target SHA-256 hash.

Arguments:

| Argument | Description |
|---|---|
| HASH | Target SHA-256 hash |
| 7 | Password length |
| 5000 | TCP communication port |
| 8081 | Dashboard port |

Keep the Coordinator terminal running.

---

## 3. Worker Setup (Other Laptops)

Each laptop will act as an independent Worker.

### Step 1: Get the Project

Clone the repository or copy the project folder to the laptop.

### Step 2: Compile the Project

Open PowerShell inside the project directory:

```powershell
Get-ChildItem -Recurse src -Filter *.java |
ForEach-Object { $_.FullName } |
Set-Content sources.txt

javac -d bin (Get-Content sources.txt)
```

### Step 3: Test the Connection

Replace `192.168.1.4` with the Coordinator's actual IP:

```powershell
Test-NetConnection 192.168.1.4 -Port 5000
```

Expected result:

```text
TcpTestSucceeded : True
```

If the result is `False`, check:
- Both laptops are on the same network.
- The Coordinator is running.
- Windows Firewall allows TCP port 5000.
- The Coordinator is listening on the network interface, not only localhost.

### Step 4: Start the Worker

```powershell
java -cp bin hashcracker.worker.Worker 192.168.1.4 5000 worker1
```

> The Coordinator also exposes the same jobs to the Flutter **Mobile Worker**
> over WebSocket port **5001** (configurable as the 7th Coordinator argument).
> See section 3A below.

Each Worker must have a unique ID.

Examples:

**Laptop 2:**

```powershell
java -cp bin hashcracker.worker.Worker 192.168.1.4 5000 worker2
```

**Laptop 3:**

```powershell
java -cp bin hashcracker.worker.Worker 192.168.1.4 5000 worker3
```

**Laptop 4:**

```powershell
java -cp bin hashcracker.worker.Worker 192.168.1.4 5000 worker4
```

---

## 3A. Mobile Worker (Flutter Android)

The `mobile_worker/` folder contains a Flutter app that behaves like a normal
worker: it registers, receives chunks, hashes them in Dart isolates and reports
results/heartbeats. It uses WebSocket port **5001** by default.

### Coordinator firewall rule for mobile

Run PowerShell as Administrator on the Coordinator laptop:

```powershell
New-NetFirewallRule `
  -DisplayName "HashCracker Mobile WebSocket" `
  -Direction Inbound `
  -Protocol TCP `
  -LocalPort 5001 `
  -Action Allow
```

### Run the app

```powershell
cd mobile_worker
flutter pub get
flutter run -d <android-device-id>
```

Enter the Coordinator's LAN IP (for example `192.168.1.4`) and port `5001`, then
press **Connect**. The phone must be on the same Wi-Fi/LAN as the Coordinator.

A prebuilt APK can be produced with:

```powershell
flutter build apk --release
```

The output is
`mobile_worker/build/app/outputs/flutter-apk/app-release.apk`.

> Do not enter the Java worker port `5000` in the mobile app; Java Workers still
> use TCP 5000, while Flutter uses the WebSocket port `5001`.

---

## 4. Open the Dashboard

From any laptop connected to the same network, open:

```text
http://192.168.1.4:8081
```

The dashboard displays:
- Connected devices.
- Worker status.
- Individual hashing speed.
- Aggregate cluster throughput.
- Keyspace progress.
- Search results.

---

## 5. Testing Checklist

- [ ] Coordinator starts successfully.
- [ ] Worker 1 connects successfully.
- [ ] Worker 2 connects successfully.
- [ ] Worker 3 connects successfully.
- [ ] All workers appear on the dashboard.
- [ ] Different workers receive chunks.
- [ ] Workers process chunks simultaneously.
- [ ] Hashing speed and aggregate throughput update during execution.
- [ ] Password is recovered successfully.
- [ ] ABORT is broadcast to the other workers after a password is found.

---

## 6. Important Notes

1. Keep the Coordinator running throughout the experiment.
2. All workers must connect to the Coordinator's actual LAN IPv4 address.
3. Every Worker must use a unique ID.
4. All devices must use compatible project versions and configuration.
5. If the Coordinator laptop reconnects to Wi-Fi, its IP address may change.
6. Do not use `127.0.0.1` or `localhost` when connecting from another laptop.
7. Use a password charset that includes all characters in the test password.

### Network Architecture

```text
                 Coordinator Laptop
                    192.168.1.4
                         |
                   TCP Port 5000
                         |
          +--------------+--------------+
          |              |              |
       Worker 1       Worker 2       Worker 3
       Laptop 2       Laptop 3       Laptop 4
          |              |              |
          +--------------+--------------+
                         |
                  Shared Keyspace
                  Distributed Chunks
```

**Result:** Multiple physical laptops participate in the same distributed password-cracking experiment, with the Coordinator managing the work centrally.