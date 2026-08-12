/// 촬영 전 선택하는 악보 줄 수 — trans-note.vercel.app의 "오른손 1개 / 대보표(2개)"
/// 모드 선택을 그대로 따온 것. capture_screen.dart와 camera_capture_screen.dart가
/// 공유해서 쓰는 독립 파일 (두 화면이 서로를 import하는 순환 참조를 피하기 위함).
enum StaffMode { single, grand }
