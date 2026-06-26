import { Constants } from '../common/Constants';
import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { curves } from '@kit.ArkUI';

const GUIDE_STORE_NAME: string = 'islandcam_guide';
const KEY_GUIDE_DISMISSED: string = 'guide_dismissed';

/** 引导页数据类 */
class GuidePageItem {
  icon: string = '';
  title: string = '';
  desc: string = '';

  constructor(icon: string, title: string, desc: string) {
    this.icon = icon;
    this.title = title;
    this.desc = desc;
  }
}

/**
 * IslandCam 引导页
 *
 * 首次启动时展示软件用法，点击"不再提醒"后持久化到 preferences，下次不再显示
 */
@Component
export struct OnboardingGuide {
  @State private currentPage: number = 0;
  @Link showGuide: boolean;
  private context: common.UIAbilityContext | null = null;
  private swiperController: SwiperController = new SwiperController();

  // 引导页内容
  private readonly pages: GuidePageItem[] = [
    new GuidePageItem('\u{1F447}', '下滑拍照', '在屏幕任意位置下滑，拉出灵动岛取景框，松手后即可预览相机画面'),
    new GuidePageItem('\u{1F4F8}', '按下快门', '点击底部圆形快门按钮拍照，照片会自动保存到照片墙'),
    new GuidePageItem('\u{1F5BC}', '照片墙', '拍摄的照片会实时显示在下方照片墙中，点击「查看全部」可进入图库浏览和管理'),
    new GuidePageItem('\u2699\uFE0F', '更多功能', '左滑打开设置面板，切换闪光灯、前后摄像头；在图库中点击「管理」可删除照片')
  ];

  aboutToAppear(): void {
    this.context = getContext(this) as common.UIAbilityContext;
  }

  /** 持久化"不再提醒"标记 */
  private async dismissForever(): Promise<void> {
    if (!this.context) return;
    try {
      const store = await preferences.getPreferences(this.context, GUIDE_STORE_NAME);
      await store.put(KEY_GUIDE_DISMISSED, true);
      await store.flush();
    } catch (_e) {}
    this.showGuide = false;
  }

  build() {
    Stack() {
      // 半透明暗色背景
      Column()
        .width('100%').height('100%')
        .backgroundColor('rgba(0,0,0,0.75)')
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])

      Column() {
        // 顶部跳过
        Row() {
          Blank()
          Text('跳过')
            .fontSize(14)
            .fontColor('rgba(255,255,255,0.6)')
            .padding({ left: 16, right: 16, top: 10, bottom: 10 })
            .onClick(() => { this.showGuide = false; })
        }
        .width('100%')
        .padding({ top: 50 })

        // 内容滑动区 — 使用 Swiper 原生分页
        Swiper(this.swiperController) {
          ForEach(this.pages, (page: GuidePageItem, index: number) => {
            Column() {
              // 图标
              Text(page.icon)
                .fontSize(56)
                .margin({ bottom: 20 })

              // 标题
              Text(page.title)
                .fontSize(24)
                .fontColor('#FFFFFF')
                .fontWeight(FontWeight.Bold)
                .margin({ bottom: 16 })

              // 描述
              Text(page.desc)
                .fontSize(15)
                .fontColor('rgba(255,255,255,0.75)')
                .lineHeight(24)
                .textAlign(TextAlign.Center)
                .maxLines(3)
                .width('80%')
            }
            .width('100%')
            .justifyContent(FlexAlign.Center)
            .alignItems(HorizontalAlign.Center)
            .padding({ left: 32, right: 32 })
          }, (page: GuidePageItem, index: number) => `guide_${index}`)
        }
        .width('100%')
        .layoutWeight(1)
        .indicator(false)
        .loop(false)
        .autoPlay(false)
        .onChange((index: number) => {
          this.currentPage = index;
        })

        // 页码指示器
        Row({ space: 8 }) {
          ForEach(this.pages, (_page: GuidePageItem, index: number) => {
            Column()
              .width(this.currentPage === index ? 20 : 8)
              .height(8)
              .borderRadius(4)
              .backgroundColor(this.currentPage === index ? Constants.COLOR_ACCENT : 'rgba(255,255,255,0.3)')
              .animation({ duration: 250, curve: curves.springCurve(0, 1, 0.3, 0.7) })
          }, (_page: GuidePageItem, index: number) => `dot_${index}`)
        }
        .margin({ top: 24, bottom: 16 })

        // 按钮区
        Row() {
          // 不再提醒
          Text('不再提醒')
            .fontSize(14)
            .fontColor('rgba(255,255,255,0.5)')
            .padding({ left: 16, right: 16, top: 12, bottom: 12 })
            .onClick(() => { this.dismissForever(); })

          Blank()

          // 下一页 / 开始使用
          if (this.currentPage < this.pages.length - 1) {
            Row() {
              Text('下一步')
                .fontSize(15)
                .fontColor(Constants.COLOR_BLACK)
                .fontWeight(FontWeight.Medium)
            }
            .padding({ left: 24, right: 24, top: 12, bottom: 12 })
            .borderRadius(24)
            .backgroundColor(Constants.COLOR_ACCENT)
            .onClick(() => {
              this.swiperController.showNext();
            })
          } else {
            Row() {
              Text('开始使用')
                .fontSize(15)
                .fontColor('#FFFFFF')
                .fontWeight(FontWeight.Medium)
            }
            .padding({ left: 24, right: 24, top: 12, bottom: 12 })
            .borderRadius(24)
            .backgroundColor(Constants.PICO_BODY)
            .onClick(() => { this.showGuide = false; })
          }
        }
        .width('100%')
        .padding({ left: 16, right: 16, bottom: 40 })
      }
      .width('100%').height('100%')
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
    }
    .width('100%').height('100%')
  }
}
