# transnote_app

trans-note.vercel.app 웹 데모를 참고해 새로 만든 별도의 TransNote Flutter 앱. 저장소 루트에
이미 있는 `musicscore_flutter`(스플래시/홈메뉴/8페이지 튜토리얼 등, Glory Music·QuickScan UI
킷 기반)와는 **독립된 별개의 Flutter 프로젝트**다 — 서로 겹치지 않게 이 하위 폴더에 따로 뒀다.

## 실행

```bash
cd transnote_app
flutter pub get
flutter run           # 연결된 폰/에뮬레이터
flutter run -d chrome  # 브라우저
flutter build apk --release
```

## 구성

- 4개 진입점: 튜토리얼 / 악보(샘플 4곡) / 촬영(카메라·갤러리) / 연습(순차 연주, 미리듣기·BPM·반주모드)
- `lib/services/omr_service.dart`: 저장소 루트의 `server.py` `POST /api/recognize`와 연동
  (`kOmrServerUrl` 상수를 서버 PC의 LAN IP로 맞춰야 함)
- `lib/services/audio_service.dart`: 사운드 파일 없이 톤을 즉석 합성해 재생 (웹/네이티브 백엔드 분리)
- `lib/widgets/notation_widget.dart` / `piano_widget.dart`: `webpage/js/notation.js`·`samples.js`의
  실제 렌더링 규칙을 CustomPainter로 포팅

## 알려진 제한

- OMR 서버가 켜져 있어야 촬영→변환이 동작한다 (서버 없이도 나머지 화면은 정상 동작).
- 로그인/악보 저장 기능은 아직 없음.
- 반주 모드는 미리듣기(▶) 재생 중에만 왼손 파트가 같이 들리는 방식으로 동작 — 직접 연주(Wait
  Mode) 중에는 오른손만 연습한다(사용자 속도에 반주를 동기화할 방법이 없어서).
