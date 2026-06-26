import { PolaroidStyle, PolaroidStyles } from '../models/PolaroidStyle';
import { curves } from '@kit.ArkUI';

/**
 * 相纸选择面板组件
 */
@Component
export struct StyleSelectorPanel {
  // 当前选中的样式ID
  @Prop currentStyleId: string = 'classic';
  // 样式选择回调
  onStyleSelected: (style: PolaroidStyle) => void = () => {};
  
  // 内部状态
  @State private panelOpacity: number = 0;
  @State private panelTranslateY: number = 50;
  
  aboutToAppear(): void {
    // 入场动画
    animateTo({ duration: 350, curve: curves.springCurve(0, 1, 0.4, 0.8) }, () => {
      this.panelOpacity = 1;
      this.panelTranslateY = 0;
    });
  }
  
  build() {
    Column() {
      // 标题栏
      Row() {
        Text('选择相纸风格')
          .fontSize(18)
          .fontColor('#FFFFFF')
          .fontWeight(FontWeight.Medium)
      }
      .width('100%')
      .padding({ left: 20, right: 20, top: 20, bottom: 16 })
      
      // 相纸样式网格
      Grid() {
        ForEach(PolaroidStyles.getAllStyles(), (style: PolaroidStyle) => {
          GridItem() {
            this.StyleCard(style)
          }
        }, (style: PolaroidStyle) => style.id)
      }
      .columnsTemplate('1fr 1fr 1fr')
      .rowsGap(16)
      .columnsGap(12)
      .width('100%')
      .padding({ left: 16, right: 16, bottom: 20 })
      .layoutWeight(1)
    }
    .width('100%')
    .backgroundColor('rgba(30,20,14,0.95)')
    .borderRadius({ topLeft: 24, topRight: 24 })
    .opacity(this.panelOpacity)
    .translate({ y: this.panelTranslateY })
  }
  
  /**
   * 单个相纸样式卡片
   */
  @Builder
  StyleCard(style: PolaroidStyle) {
    Column() {
      // 相纸预览缩略图
      Stack() {
        // 相纸边框
        Column() {
          // 照片区域（用渐变色模拟）
          Column()
            .width('100%')
            .aspectRatio(1)
            .linearGradient({
              angle: 135,
              colors: [
                ['rgba(200,180,160,0.3)', 0],
                ['rgba(180,160,140,0.5)', 1]
              ]
            })
          
          // 底部白边
          Column() {
            Text(style.name)
              .fontSize(8)
              .fontColor(style.customTextColor)
              .textAlign(TextAlign.Center)
          }
          .width('100%')
          .height(30)
          .justifyContent(FlexAlign.Center)
        }
        .width('100%')
        .backgroundColor(style.frameColor)
        .padding(6)
        .borderRadius(2)
        
        // 选中标记
        if (this.currentStyleId === style.id) {
          Column() {
            Text('✓')
              .fontSize(16)
              .fontColor('#FFFFFF')
              .fontWeight(FontWeight.Bold)
          }
          .width(24)
          .height(24)
          .backgroundColor('#D4A574')
          .borderRadius(12)
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
          .position({ x: '70%', y: 5 })
        }
      }
      .width('100%')
      
      // 样式名称
      Text(style.name)
        .fontSize(12)
        .fontColor('#E8D5C0')
        .fontWeight(this.currentStyleId === style.id ? FontWeight.Medium : FontWeight.Normal)
        .margin({ top: 8 })
      
      // 样式描述
      Text(style.description)
        .fontSize(10)
        .fontColor('#A89580')
        .margin({ top: 2 })
    }
    .width('100%')
    .padding(8)
    .borderRadius(8)
    .backgroundColor(this.currentStyleId === style.id ? 'rgba(212,165,116,0.2)' : 'rgba(50,35,25,0.5)')
    .border({
      width: this.currentStyleId === style.id ? 2 : 1,
      color: this.currentStyleId === style.id ? '#D4A574' : 'rgba(212,165,116,0.3)'
    })
    .onClick(() => {
      if (this.currentStyleId !== style.id) {
        this.onStyleSelected(style);
      }
    })
  }
}
