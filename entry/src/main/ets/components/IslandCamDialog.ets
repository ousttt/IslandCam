import { Constants } from '../common/Constants';

/**
 * IslandCam 设备界面
 * Stack 布局：全屏红色机身 + 小取景窗镂空 + 控制按钮
 * 取景窗小巧精致，有淡淡黑边，像拍立得相机的光学取景器
 */
@CustomDialog
export struct IslandCamDialog {
  controller: CustomDialogController;
  onCollapse: () => void = () => {};
  onShutterPress: () => void = () => {};
  onCameraSwitch: () => void = () => {};
  onFlashToggle: () => void = () => {};
  recentPhotos: string[] = [];

  /** 取景窗大小（小巧精致） */
  private vfSize: number = 130;

  build() {
    Stack() {
      // 全屏红色机身
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor(Constants.PICO_BODY)
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])

      // 取景窗镂空 — 小方形，让相机画面透出来
      Column()
        .width(this.vfSize)
        .height(this.vfSize)
        .borderRadius(6)
        .border({ width: 2.5, color: 'rgba(0,0,0,0.5)' })
        .shadow({ radius: 8, color: 'rgba(0,0,0,0.3)', offsetX: 0, offsetY: 2 })
        .position({ x: '50%', y: 56 })
        .translate({ x: -(this.vfSize / 2), y: 0 })

      // 前景 UI：品牌、按钮、缩略图
      Column() {
        // 顶部留空（取景窗区域）
        Column().height(this.vfSize + 90)

        // 品牌文字
        Text('island cam')
          .fontSize(14)
          .fontColor(Constants.PICO_TEXT)
          .fontWeight(FontWeight.Bold)
          .letterSpacing(4)
          .padding({ top: 8, bottom: 20 })

        // 三色按钮行
        Row() {
          // 关闭（绿色 ✕）
          Stack() {
            Circle().width(44).height(44).fill(Constants.PICO_BTN_GREEN)
            Text('\u2715').fontSize(20).fontColor(Color.White).fontWeight(FontWeight.Bold)
          }
          .onClick(() => {
            this.onCollapse();
            this.controller.close();
          })

          Blank().width(36)

          // 快门（橙色）
          Stack() {
            Circle().width(62).height(62).fill(Constants.PICO_BTN_ORANGE_OUTER)
            Circle().width(48).height(48).fill(Constants.PICO_BTN_ORANGE_INNER)
          }
          .onClick(() => { this.onShutterPress(); })

          Blank().width(36)

          // 翻转（灰色 ↻）
          Stack() {
            Circle().width(44).height(44).fill(Constants.PICO_BTN_GRAY)
            Text('\u21BB').fontSize(22).fontColor(Color.White).fontWeight(FontWeight.Bold)
          }
          .onClick(() => { this.onCameraSwitch(); })
        }
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)

        Blank()

        // 缩略图条
        Row({ space: 10 }) {
          ForEach(this.getThumbnails(), (uri: string) => {
            Image(uri)
              .width(44).height(44)
              .objectFit(ImageFit.Cover)
              .borderRadius(6)
              .border({ width: 1.5, color: 'rgba(255,255,255,0.3)' })
          })
        }
        .width('100%')
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .padding({ bottom: 40 })
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
      }
      .width('100%')
      .height('100%')
    }
    .width('100%')
    .height('100%')
  }

  private getThumbnails(): string[] {
    const result: string[] = [];
    for (let i = 0; i < this.recentPhotos.length && i < 4; i++) {
      result.push(this.recentPhotos[i]);
    }
    return result;
  }
}
