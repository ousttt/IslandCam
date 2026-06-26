import { common } from '@kit.AbilityKit';
import { image } from '@kit.ImageKit';
import { fileIo } from '@kit.CoreFileKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { util } from '@kit.ArkTS';
import { promptAction, curves } from '@kit.ArkUI';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { PolaroidStyle, PolaroidStyles } from '../models/PolaroidStyle';
import { StyleSelectorPanel } from './StyleSelectorPanel';

const TAG: string = 'PolaroidEditor';
const LOG_DOMAIN: number = 0xFF00;

// ===== 统一尺寸系统 =====
// 核心思路：预览效果好看，Canvas完全按照预览比例绘制
// 预览是基准，Canvas按比例缩放

// 预览尺寸（基准，屏幕显示用）
const PREVIEW_WIDTH: number = 280;               // 预览总宽度 280vp（约75%屏幕宽）
const PREVIEW_BORDER: number = 12;               // 边框 12vp
const PREVIEW_BOTTOM: number = 90;               // 底部白边 90vp
const PREVIEW_PHOTO: number = PREVIEW_WIDTH - PREVIEW_BORDER * 2;  // 照片 256vp
const PREVIEW_DATE_FONT: number = 11;            // 日期字体 11vp
const PREVIEW_CUSTOM_FONT: number = 15;          // 自定义文字 15vp

// Canvas尺寸（保存图片用）- 按预览比例计算
const CANVAS_PHOTO: number = 800;                // 照片 800px（固定）
const SCALE: number = CANVAS_PHOTO / PREVIEW_PHOTO;  // 缩放比例 3.125
const CANVAS_BORDER: number = Math.round(PREVIEW_BORDER * SCALE);  // 边框 38px
const CANVAS_BOTTOM: number = Math.round(PREVIEW_BOTTOM * SCALE);  // 底部 281px
// 字体需要更大才能匹配预览的视觉效果（vp和px的视觉感知不同）
const CANVAS_DATE_FONT: number = 60;             // 日期字体 60px
const CANVAS_CUSTOM_FONT: number = 80;           // 自定义文字 80px

// 兼容旧代码的常量
const PHOTO_SIZE: number = CANVAS_PHOTO;
const BORDER_TOP: number = CANVAS_BORDER;
const BORDER_SIDE: number = CANVAS_BORDER;
const BORDER_BOTTOM: number = CANVAS_BOTTOM;
const CANVAS_W: number = CANVAS_PHOTO + CANVAS_BORDER * 2;
const CANVAS_H: number = CANVAS_PHOTO + CANVAS_BORDER + CANVAS_BOTTOM;

/**
 * 拍立得编辑器组件
 *
 * 方案：
 * - 预览用 ArkUI 布局（所见即所得）
 * - 保存用隐藏 Canvas 渲染：Canvas2D drawImage + fillText → toDataURL → base64 解码 → 相册
 * - 完全绕开 @kit.GraphicsKit 和 componentSnapshot
 */
@Component
export struct PolaroidEditor {
  // === 输入属性 ===
  @Prop srcUri: string = '';
  onClose: () => void = () => {};

  // === 内部状态 ===
  @State private showDate: boolean = true;
  @State private customText: string = '';
  @State private isEditingText: boolean = false;
  @State private isSaving: boolean = false;
  @State private previewScale: number = 0.85;
  @State private previewOpacity: number = 0;
  @State private currentStyle: PolaroidStyle = PolaroidStyles.CLASSIC;
  @State private showStyleSelector: boolean = false;

  private context: common.UIAbilityContext | null = null;
  private settings: RenderingContextSettings = new RenderingContextSettings(true);
  private canvasCtx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings);
  private canvasReady: boolean = false;

  aboutToAppear(): void {
    this.context = getContext(this) as common.UIAbilityContext;
    animateTo({ duration: 400, curve: curves.springCurve(0, 1, 0.3, 0.7) }, () => {
      this.previewScale = 1.0;
      this.previewOpacity = 1;
    });
  }

  /**
   * 格式化当前日期时间
   */
  private getDateTimeString(): string {
    const now: Date = new Date();
    const y: number = now.getFullYear();
    const m: string = String(now.getMonth() + 1).padStart(2, '0');
    const d: string = String(now.getDate()).padStart(2, '0');
    const h: string = String(now.getHours()).padStart(2, '0');
    const min: string = String(now.getMinutes()).padStart(2, '0');
    return `${y}.${m}.${d}  ${h}:${min}`;
  }

  /**
   * 从 srcUri 加载源照片为 PixelMap（缩放到 PHOTO_SIZE）
   */
  private async loadSourcePixelMap(): Promise<image.PixelMap | null> {
    try {
      const srcFile: fileIo.File = await fileIo.open(this.srcUri, fileIo.OpenMode.READ_ONLY);
      const stat: fileIo.Stat = await fileIo.stat(this.srcUri);
      const fileSize: number = stat.size;
      const buffer: ArrayBuffer = new ArrayBuffer(fileSize);
      await fileIo.read(srcFile.fd, buffer);
      await fileIo.close(srcFile.fd);

      const src: image.ImageSource = image.createImageSource(buffer);
      const desiredSize: image.Size = { width: PHOTO_SIZE, height: PHOTO_SIZE };
      const options: image.DecodingOptions = {
        desiredSize: desiredSize,
        editable: false
      };
      const pm: image.PixelMap = await src.createPixelMap(options);
      src.release();
      return pm;
    } catch (err) {
      hilog.error(LOG_DOMAIN, TAG, `loadSourcePixelMap 失败: ${JSON.stringify(err)}`);
      return null;
    }
  }

  /**
   * 在 Canvas 上绘制拍立得图片
   */
  private drawPolaroidOnCanvas(photo: image.PixelMap): void {
    const ctx: CanvasRenderingContext2D = this.canvasCtx;
    const style: PolaroidStyle = this.currentStyle;
    
    // 画布尺寸
    const canvasW: number = CANVAS_PHOTO + CANVAS_BORDER * 2;
    const canvasH: number = CANVAS_PHOTO + CANVAS_BORDER + CANVAS_BOTTOM;

    // 相纸底色
    ctx.fillStyle = style.frameColor;
    ctx.fillRect(0, 0, canvasW, canvasH);

    // 照片区域
    ctx.drawImage(photo, CANVAS_BORDER, CANVAS_BORDER, CANVAS_PHOTO, CANVAS_PHOTO);

    // 日期水印（右下角）
    if (this.showDate) {
      ctx.fillStyle = style.dateColor;
      ctx.font = `${CANVAS_DATE_FONT}px sans-serif`;
      ctx.textAlign = 'right';
      const dateX: number = canvasW - CANVAS_BORDER - 16;
      const dateY: number = canvasH - 20;
      ctx.fillText(this.getDateTimeString(), dateX, dateY);
    }

    // 自定义文字（底部白边居中）
    if (this.customText.length > 0) {
      ctx.fillStyle = style.customTextColor;
      ctx.font = `${CANVAS_CUSTOM_FONT}px sans-serif`;
      ctx.textAlign = 'center';
      const customX: number = canvasW / 2;
      const customY: number = canvasH - CANVAS_BOTTOM / 2 + 10;
      ctx.fillText(this.customText, customX, customY);
    }
  }

  /**
   * 保存拍立得照片到相册
   */
  /**
   * 保存到相册（使用组件截图，完全所见即所得）
   */
  private async saveToGallery(): Promise<void> {
    if (this.isSaving || !this.context) return;
    this.isSaving = true;

    try {
      this.isEditingText = false;
      await this.delay(100);

      // 使用组件截图API截取预览组件
      const pixelMap: image.PixelMap = await this.getUIContext().getComponentSnapshot().get(
        'polaroid_preview',
        { scale: 2, waitUntilRenderFinished: true }
      );

      // 将PixelMap打包为JPEG
      const imagePacker: image.ImagePacker = image.createImagePacker();
      const packOpts: image.PackingOption = { format: 'image/jpeg', quality: 92 };
      const buffer: ArrayBuffer = await imagePacker.packing(pixelMap, packOpts);

      // 写入系统相册
      const phHelper: photoAccessHelper.PhotoAccessHelper =
        photoAccessHelper.getPhotoAccessHelper(this.context);
      const newUri: string = await phHelper.createAsset(photoAccessHelper.PhotoType.IMAGE, 'jpg');
      const destFile: fileIo.File =
        await fileIo.open(newUri, fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE);
      await fileIo.write(destFile.fd, buffer);
      await fileIo.close(destFile.fd);

      // 释放资源
      imagePacker.release();
      pixelMap.release();

      hilog.info(LOG_DOMAIN, TAG, '拍立得照片保存成功');
      promptAction.showToast({ message: '拍立得照片已保存到相册 🎞️', duration: 2500 });
    } catch (err) {
      hilog.error(LOG_DOMAIN, TAG, `保存失败: ${JSON.stringify(err)}`);
      promptAction.showToast({ message: '保存失败，请重试', duration: 2000 });
    } finally {
      this.isSaving = false;
    }
  }

  private delay(ms: number): Promise<void> {
    return new Promise<void>((resolve: (value: void) => void) => {
      setTimeout(() => resolve(), ms);
    });
  }

  build() {
    Stack() {
      // ===== 主界面 =====
      Column() {
        // 顶部导航栏
        Row() {
          Text('\u2715')
            .fontSize(22)
            .fontColor('#FFFFFF')
            .padding({ left: 16, right: 16, top: 10, bottom: 10 })
            .onClick(() => {
              this.closeWithAnimation();
            })

          Blank()

          Text('拍立得')
            .fontSize(17)
            .fontColor('#FFFFFF')
            .fontWeight(FontWeight.Medium)
            .opacity(0.9)

          Blank()

          Text('\u2715')
            .fontSize(22)
            .fontColor('transparent')
            .padding({ left: 16, right: 16, top: 10, bottom: 10 })
        }
        .width('100%')
        .padding({ top: 50 })

        // 拍立得预览卡片（ArkUI 布局实时渲染）
        Column() {
          this.PolaroidPreview()
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)

        // 底部控制面板
        this.ControlPanel()
      }
      .width('100%')
      .height('100%')
      .backgroundColor('rgba(20,12,8,0.92)')
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
      .scale({ x: this.previewScale, y: this.previewScale })
      .opacity(this.previewOpacity)

      // ===== 隐藏画布（仅用于生成保存图片） =====
      Canvas(this.canvasCtx)
        .width(CANVAS_W)
        .height(CANVAS_H)
        .onReady(() => {
          this.canvasReady = true;
          hilog.info(LOG_DOMAIN, TAG, '保存画布就绪');
        })
        .opacity(0)
        .zIndex(-1)

      // ===== 相纸风格选择面板 =====
      if (this.showStyleSelector) {
        Column() {
          Blank()
          
          StyleSelectorPanel({
            currentStyleId: this.currentStyle.id,
            onStyleSelected: (style: PolaroidStyle) => {
              this.currentStyle = style;
              animateTo({ duration: 250, curve: curves.springCurve(0, 1, 0.25, 0.7) }, () => {
                this.showStyleSelector = false;
              });
            }
          })
        }
        .width('100%')
        .height('100%')
        .backgroundColor('rgba(0,0,0,0.6)')
        .onClick(() => {
          animateTo({ duration: 250, curve: curves.springCurve(0, 1, 0.25, 0.7) }, () => {
            this.showStyleSelector = false;
          });
        })
        .zIndex(10)
      }
    }
    .width('100%')
    .height('100%')
  }

  /**
   * 拍立得预览卡片（ArkUI 布局，所见即所得）
   */
  @Builder
  PolaroidPreview() {
    Column() {
      // 照片区域
      Image(this.srcUri)
        .width('100%')
        .aspectRatio(1)
        .objectFit(ImageFit.Cover)
        .interpolation(ImageInterpolation.High)

      // 底部白边区域
      Column() {
        if (this.customText.length > 0) {
          Text(this.customText)
            .fontSize(PREVIEW_CUSTOM_FONT)
            .fontColor(this.currentStyle.customTextColor)
            .fontWeight(FontWeight.Medium)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .textAlign(TextAlign.Center)
            .width('100%')
            .padding({ left: 16, right: 16 })
        } else if (!this.isEditingText) {
          Text('点击下方编辑文字...')
            .fontSize(13)
            .fontColor('#C8B89A')
            .fontStyle(FontStyle.Italic)
            .textAlign(TextAlign.Center)
            .width('100%')
            .opacity(0.6)
        }

        Blank()

        if (this.showDate) {
          Row() {
            Blank()
            Text(this.getDateTimeString())
              .fontSize(PREVIEW_DATE_FONT)
              .fontColor(this.currentStyle.dateColor)
              .opacity(0.8)
          }
          .width('100%')
          .padding({ right: 16 })
        }
      }
      .width('100%')
      .height(PREVIEW_BOTTOM)
      .padding({ left: 16, right: 16, top: 10, bottom: 10 })
    }
    .width('75%')
    .backgroundColor(this.currentStyle.frameColor)
    .padding({ left: PREVIEW_BORDER, right: PREVIEW_BORDER, top: PREVIEW_BORDER })
    .borderRadius(4)
    .shadow({ radius: 20, color: this.currentStyle.shadowColor, offsetX: 2, offsetY: 8 })
    .id('polaroid_preview')  // 添加id用于组件截图
  }

  /**
   * 底部控制面板
   */
  @Builder
  ControlPanel() {
    Column() {
      // 相纸风格选择
      Row() {
        Text('相纸风格')
          .fontSize(15)
          .fontColor('#E8D5C0')
          .fontWeight(FontWeight.Medium)

        Blank()

        Text(this.currentStyle.name)
          .fontSize(14)
          .fontColor('#D4A574')
          .fontWeight(FontWeight.Medium)

        Text('>')
          .fontSize(14)
          .fontColor('#D4A574')
          .margin({ left: 4 })
      }
      .width('100%')
      .padding({ left: 20, right: 16, top: 14, bottom: 14 })
      .onClick(() => {
        animateTo({ duration: 250, curve: curves.springCurve(0, 1, 0.25, 0.7) }, () => {
          this.showStyleSelector = true;
        });
      })

      Divider()
        .width('85%')
        .color('rgba(212,165,116,0.2)')
        .margin({ top: 2, bottom: 2 })

      // 日期水印开关
      Row() {
        Text('日期水印')
          .fontSize(15)
          .fontColor('#E8D5C0')
          .fontWeight(FontWeight.Medium)

        Blank()

        Toggle({ type: ToggleType.Switch, isOn: this.showDate })
          .onChange((isOn: boolean) => {
            this.showDate = isOn;
          })
          .selectedColor('#D4A574')
      }
      .width('100%')
      .padding({ left: 20, right: 16, top: 14, bottom: 14 })

      // 自定义文字编辑
      Column() {
        Row() {
          Text('自定义文字')
            .fontSize(15)
            .fontColor('#E8D5C0')
            .fontWeight(FontWeight.Medium)

          Blank()

          if (this.customText.length > 0) {
            Text(this.customText)
              .fontSize(13)
              .fontColor('#D4A574')
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .constraintSize({ maxWidth: 120 })
          }

          Text(this.isEditingText ? '收起' : '编辑')
            .fontSize(14)
            .fontColor('#D4A574')
            .fontWeight(FontWeight.Medium)
            .padding({ left: 12, right: 4, top: 6, bottom: 6 })
            .onClick(() => {
              animateTo({ duration: 250, curve: curves.springCurve(0, 1, 0.25, 0.7) }, () => {
                this.isEditingText = !this.isEditingText;
              });
            })
        }
        .width('100%')
        .padding({ left: 20, right: 16, top: 10, bottom: 6 })

        if (this.isEditingText) {
          Row() {
            TextInput({ text: this.customText, placeholder: '写点什么吧...' })
              .fontSize(15)
              .fontColor('#5C3D2E')
              .placeholderColor('#C8B89A')
              .backgroundColor('#3D2B1F')
              .borderRadius(12)
              .padding({ left: 14, right: 14 })
              .height(44)
              .onChange((value: string) => {
                this.customText = value;
              })
              .type(InputType.Normal)

            if (this.customText.length > 0) {
              Text('清除')
                .fontSize(13)
                .fontColor('#FF6B6B')
                .padding({ left: 10, right: 10, top: 10, bottom: 10 })
                .onClick(() => {
                  this.customText = '';
                })
            }
          }
          .width('100%')
          .padding({ left: 20, right: 16, top: 4, bottom: 10 })
          .transition(
            TransitionEffect.OPACITY.animation({ duration: 250, curve: curves.springCurve(0, 1, 0.25, 0.7) })
          )
        }
      }
      .width('100%')

      Divider()
        .width('85%')
        .color('rgba(212,165,116,0.2)')
        .margin({ top: 6, bottom: 6 })

      // 保存按钮
      Button() {
        Row({ space: 8 }) {
          Text('🎞️')
            .fontSize(18)
          Text(this.isSaving ? '生成中...' : '保存到相册')
            .fontSize(16)
            .fontColor('#FFFFFF')
            .fontWeight(FontWeight.Medium)
        }
      }
      .width('80%')
      .height(50)
      .backgroundColor('#D4A574')
      .borderRadius(25)
      .enabled(!this.isSaving)
      .opacity(this.isSaving ? 0.6 : 1)
      .margin({ top: 10, bottom: 40 })
      .onClick(() => {
        this.saveToGallery();
      })
    }
    .width('100%')
    .backgroundColor('rgba(30,20,14,0.95)')
    .borderRadius({ topLeft: 24, topRight: 24 })
    .padding({ bottom: 10 })
  }

  /**
   * 关闭动画
   */
  private closeWithAnimation(): void {
    animateTo({ duration: 300, curve: curves.springCurve(0, 1, 0.2, 0.8) }, () => {
      this.previewScale = 0.85;
      this.previewOpacity = 0;
    });
    setTimeout(() => {
      this.onClose();
    }, 280);
  }
}
