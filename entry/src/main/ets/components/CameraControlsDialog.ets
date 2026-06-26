import { Constants } from '../common/Constants';

/**
 * 相机控制按钮对话框
 * 使用 @CustomDialog 确保渲染在原生 camera surface 之上
 * 定位在屏幕底部，紧凑浮动条设计
 */
@CustomDialog
export struct CameraControlsDialog {
  controller: CustomDialogController;
  onCollapse: () => void = () => {};
  onShutterPress: () => void = () => {};
  onCameraSwitch: () => void = () => {};

  build() {
    Column() {
      Row() {
        // 关闭按钮（绿色 ✕）
        Stack() {
          Circle()
            .width(44).height(44)
            .fill('#4CAF50')
            .shadow({ radius: 4, color: 'rgba(0,0,0,0.2)', offsetX: 0, offsetY: 2 })
          Text('\u2715')
            .fontSize(20)
            .fontColor(Color.White)
            .fontWeight(FontWeight.Bold)
        }
        .onClick(() => {
          this.onCollapse();
          this.controller.close();
        })

        Blank().width(28)

        // 快门按钮（橙色）
        Stack() {
          Circle()
            .width(60).height(60)
            .fill('#FF9800')
            .shadow({ radius: 6, color: 'rgba(0,0,0,0.25)', offsetX: 0, offsetY: 2 })
          Circle()
            .width(46).height(46)
            .fill('#F57C00')
        }
        .onClick(() => { this.onShutterPress(); })

        Blank().width(28)

        // 翻转按钮（灰色 ↻）
        Stack() {
          Circle()
            .width(44).height(44)
            .fill('#9E9E9E')
            .shadow({ radius: 4, color: 'rgba(0,0,0,0.2)', offsetX: 0, offsetY: 2 })
          Text('\u21BB')
            .fontSize(22)
            .fontColor(Color.White)
            .fontWeight(FontWeight.Bold)
        }
        .onClick(() => { this.onCameraSwitch(); })
      }
      .justifyContent(FlexAlign.Center)
      .alignItems(VerticalAlign.Center)

      // 品牌文字
      Text('pico cam')
        .fontSize(9)
        .fontColor('#8B7355')
        .fontWeight(FontWeight.Medium)
        .letterSpacing(2)
        .padding({ top: 6 })
    }
    .width('70%')
    .padding({ left: 20, right: 20, top: 14, bottom: 14 })
    .backgroundColor('rgba(255, 253, 247, 0.92)')
    .borderRadius(28)
    .shadow({ radius: 16, color: 'rgba(44, 24, 16, 0.2)', offsetX: 0, offsetY: -4 })
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
  }
}
