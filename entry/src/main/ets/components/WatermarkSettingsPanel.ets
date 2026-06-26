import { image } from '@kit.ImageKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const TAG: string = 'WatermarkSettings';
const LOG_DOMAIN: number = 0xFF00;

/**
 * 水印样式枚举
 */
export enum WatermarkStyle {
  NONE = 0,       // 无水印
  SIMPLE = 1,     // 简单白边
  LEICA = 2,      // 徕卡风格
  TIMESTAMP = 3   // 时间戳
}

/**
 * 水印设置接口
 */
export interface WatermarkConfig {
  style: WatermarkStyle;
  showDate: boolean;
  showLocation: boolean;
  showCamera: boolean;
  customText: string;
}

/**
 * 默认水印配置
 */
export const DEFAULT_WATERMARK_CONFIG: WatermarkConfig = {
  style: WatermarkStyle.NONE,
  showDate: true,
  showLocation: false,
  showCamera: true,
  customText: ''
};

/**
 * 水印设置面板组件
 */
@Component
export struct WatermarkSettingsPanel {
  @Link config: WatermarkConfig;
  onClose: () => void = () => {};
  onApply: () => void = () => {};
  
  build() {
    Column() {
      // 顶部标题栏
      Row() {
        Text('\u2715')
          .fontSize(18)
          .fontColor('rgba(255,255,255,0.8)')
          .onClick(() => this.onClose())
          .padding(8)
        
        Blank()
        
        Text('水印设置')
          .fontSize(17)
          .fontColor('#FFFFFF')
          .fontWeight(FontWeight.Medium)
        
        Blank()
        
        Text('应用')
          .fontSize(15)
          .fontColor('#FF9800')
          .fontWeight(FontWeight.Medium)
          .onClick(() => {
            this.onApply();
            this.onClose();
          })
          .padding(8)
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 16, bottom: 12 })
      
      Divider().color('rgba(255,255,255,0.1)')
      
      Scroll() {
        Column({ space: 20 }) {
          // 水印样式选择
          Column({ space: 12 }) {
            Text('水印样式')
              .fontSize(13)
              .fontColor('rgba(255,255,255,0.6)')
              .width('100%')
            
            this.StyleSelector()
          }
          .width('100%')
          
          // 预览区域
          Column({ space: 8 }) {
            Text('效果预览')
              .fontSize(13)
              .fontColor('rgba(255,255,255,0.6)')
              .width('100%')
            
            this.PreviewCard()
          }
          .width('100%')
          
          // 详细设置
          if (this.config.style !== WatermarkStyle.NONE) {
            Column({ space: 12 }) {
              Text('详细设置')
                .fontSize(13)
                .fontColor('rgba(255,255,255,0.6)')
                .width('100%')
              
              // 显示日期
              this.SettingRow('显示日期', this.config.showDate, (v: boolean) => {
                this.config.showDate = v;
              })
              
              // 显示相机信息
              this.SettingRow('显示相机信息', this.config.showCamera, (v: boolean) => {
                this.config.showCamera = v;
              })
              
              // 自定义文字
              Column({ space: 8 }) {
                Text('自定义文字')
                  .fontSize(14)
                  .fontColor('rgba(255,255,255,0.8)')
                  .width('100%')
                
                TextInput({ placeholder: '输入自定义水印文字', text: this.config.customText })
                  .fontSize(14)
                  .fontColor('#FFFFFF')
                  .placeholderColor('rgba(255,255,255,0.4)')
                  .backgroundColor('rgba(255,255,255,0.1)')
                  .borderRadius(8)
                  .height(40)
                  .width('100%')
                  .onChange((value: string) => {
                    this.config.customText = value;
                  })
              }
              .width('100%')
            }
            .width('100%')
          }
        }
        .width('100%')
        .padding(16)
      }
      .layoutWeight(1)
      .scrollBar(BarState.Off)
    }
    .width('100%')
    .height('100%')
    .backgroundColor('rgba(20,20,20,0.95)')
    .backdropBlur(30)
  }
  
  @Builder
  StyleSelector() {
    Row({ space: 10 }) {
      // 无水印
      this.StyleOption('无', WatermarkStyle.NONE, '○')
      
      // 简单白边
      this.StyleOption('白边', WatermarkStyle.SIMPLE, '□')
      
      // 徕卡风格
      this.StyleOption('徕卡', WatermarkStyle.LEICA, 'L')
      
      // 时间戳
      this.StyleOption('时间', WatermarkStyle.TIMESTAMP, 'T')
    }
    .width('100%')
    .justifyContent(FlexAlign.SpaceBetween)
  }
  
  @Builder
  StyleOption(name: string, style: WatermarkStyle, icon: string) {
    Column() {
      Text(icon)
        .fontSize(24)
        .fontColor(this.config.style === style ? '#FFFFFF' : 'rgba(255,255,255,0.5)')
      
      Text(name)
        .fontSize(11)
        .fontColor(this.config.style === style ? '#FFFFFF' : 'rgba(255,255,255,0.5)')
        .margin({ top: 4 })
    }
    .width(70)
    .height(70)
    .borderRadius(12)
    .backgroundColor(this.config.style === style 
      ? 'rgba(255,255,255,0.2)' 
      : 'rgba(255,255,255,0.08)')
    .border({ 
      width: this.config.style === style ? 2 : 1, 
      color: this.config.style === style 
        ? 'rgba(255,255,255,0.6)' 
        : 'rgba(255,255,255,0.15)' 
    })
    .justifyContent(FlexAlign.Center)
    .onClick(() => {
      this.config.style = style;
    })
  }
  
  @Builder
  PreviewCard() {
    Column() {
      // 模拟照片预览
      Stack() {
        // 照片区域
        Column()
          .width('100%')
          .aspectRatio(1)
          .backgroundColor('#333333')
          .borderRadius(4)
        
        // 水印预览
        if (this.config.style !== WatermarkStyle.NONE) {
          Column() {
            if (this.config.style === WatermarkStyle.SIMPLE) {
              // 简单白边预览
              Column()
                .width('100%')
                .aspectRatio(1)
                .border({ width: 8, color: '#FFFFFF' })
                .borderRadius(4)
            } else if (this.config.style === WatermarkStyle.LEICA) {
              // 徕卡风格预览
              Column() {
                Row() {
                  Column() {
                    Text('ISLANDCAM')
                      .fontSize(6)
                      .fontColor('#FFFFFF')
                      .fontWeight(FontWeight.Bold)
                      .letterSpacing(1)
                    
                    if (this.config.showDate) {
                      Text('2026.06.03')
                        .fontSize(5)
                        .fontColor('rgba(255,255,255,0.7)')
                        .margin({ top: 2 })
                    }
                  }
                  .alignItems(HorizontalAlign.Start)
                  
                  Blank()
                  
                  // 红点
                  Column()
                    .width(6)
                    .height(6)
                    .borderRadius(3)
                    .backgroundColor('#E50000')
                }
                .width('100%')
                .padding({ left: 8, right: 8, top: 6, bottom: 6 })
              }
              .width('100%')
              .backgroundColor('rgba(0,0,0,0.8)')
              .position({ x: 0, y: '70%' })
            } else if (this.config.style === WatermarkStyle.TIMESTAMP) {
              // 时间戳预览
              Column() {
                Text('2026.06.03 12:00')
                  .fontSize(6)
                  .fontColor('#FFFFFF')
                  .fontWeight(FontWeight.Medium)
              }
              .width('100%')
              .padding({ top: 4, bottom: 4 })
              .backgroundColor('rgba(0,0,0,0.6)')
              .position({ x: 0, y: '80%' })
            }
          }
          .width('100%')
          .height('100%')
        }
      }
      .width('100%')
      .aspectRatio(1)
    }
    .width('100%')
    .padding(12)
    .backgroundColor('rgba(255,255,255,0.05)')
    .borderRadius(12)
  }
  
  @Builder
  SettingRow(title: string, value: boolean, onChange: (v: boolean) => void) {
    Row() {
      Text(title)
        .fontSize(14)
        .fontColor('rgba(255,255,255,0.8)')
      
      Blank()
      
      Toggle({ type: ToggleType.Switch, isOn: value })
        .selectedColor('#FF9800')
        .onChange((isOn: boolean) => {
          onChange(isOn);
        })
    }
    .width('100%')
    .padding({ top: 8, bottom: 8 })
  }
}
