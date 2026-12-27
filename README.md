# Ders Asistanı

A course assistant app for İYTE students: weekly schedule, shared deadlines confirmed by classmates, personal study planning and grade tracking. EE471 final project.

> Unofficial student project. Not affiliated with İzmir Institute of Technology.

## Status

- Flutter app (Android), Turkish / English
- Runs in demo mode: data stays on the phone, no server yet
- In progress: Django REST API + PostgreSQL (Docker, Azure), CI/CD, AI assistant (LLM with function calling, voice input)

## Run

```bash
flutter pub get
flutter run -d chrome --web-port=5555   # or a connected Android phone
```

## Project layout

| Path | Content |
|---|---|
| `lib/` | Flutter source code |
| `assets/`, `havuzlar/` | Course lists of the departments |
| `docs/` | Privacy policy and account deletion pages |
| `test/` | Tests |
