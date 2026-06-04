import { RecordingListCore } from '../components/RecordingListCore';

// 录音列表页面（路由入口）
@Entry
@Component
struct RecordingList {
  build() {
    Column() {
      RecordingListCore({ showNavigation: true })
    }
    .width('100%')
    .height('100%')
  }
}
