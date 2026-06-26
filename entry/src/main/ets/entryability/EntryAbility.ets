import { AbilityConstant, UIAbility, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';
import { abilityAccessCtrl, common, Permissions } from '@kit.AbilityKit';
import { DeviceProfile } from '../service/DeviceProfile';

const TAG: string = 'EntryAbility';
const LOG_DOMAIN: number = 0xFF00;

export default class EntryAbility extends UIAbility {
  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(LOG_DOMAIN, TAG, 'onCreate');
    AppStorage.setOrCreate<boolean>('cameraNeedResume', false);
    AppStorage.setOrCreate<boolean>('cameraNeedStop', false);
  }

  onForeground(): void {
    hilog.info(LOG_DOMAIN, TAG, 'onForeground — 通知恢复相机');
    AppStorage.set<boolean>('cameraNeedResume', true);
  }

  onBackground(): void {
    hilog.info(LOG_DOMAIN, TAG, 'onBackground — 通知停止相机');
    AppStorage.set<boolean>('cameraNeedStop', true);
  }

  async onWindowStageCreate(windowStage: window.WindowStage): Promise<void> {
    hilog.info(LOG_DOMAIN, TAG, 'onWindowStageCreate');

    // ====== 沉浸式全屏：相机预览延伸到状态栏区域 ======
    const mainWindow = windowStage.getMainWindowSync();
    // 设置全屏布局，内容延伸到状态栏和导航条区域
    mainWindow.setWindowLayoutFullScreen(true);
    // 隐藏状态栏，让相机预览铺满整个屏幕
    mainWindow.setWindowSystemBarEnable([]);
    // 保持屏幕常亮（拍照时不希望息屏）
    mainWindow.setWindowKeepScreenOn(true);

    // ====== 设备检测与适配（必须在加载页面前完成）======
    try {
      await DeviceProfile.getInstance().init(windowStage);
    } catch (_e) {
      hilog.warn(LOG_DOMAIN, TAG, '设备检测初始化失败，使用默认配置');
    }

    // ====== 先等权限结果，再加载页面 ======
    const permissions: Permissions[] = [
      'ohos.permission.CAMERA',
      'ohos.permission.WRITE_IMAGEVIDEO'
    ];

    const atManager = abilityAccessCtrl.createAtManager();
    try {
      const result = await atManager.requestPermissionsFromUser(
        this.context as common.UIAbilityContext,
        permissions
      );
      hilog.info(LOG_DOMAIN, TAG, `权限申请结果: ${JSON.stringify(result)}`);
    } catch (err) {
      hilog.error(LOG_DOMAIN, TAG, `权限申请失败: ${JSON.stringify(err)}`);
    }

    // ====== 权限结果已确定，再加载主页面 ======
    windowStage.loadContent('pages/Index', (err) => {
      if (err.code) {
        hilog.error(LOG_DOMAIN, TAG, `页面加载失败: ${JSON.stringify(err)}`);
        return;
      }
      hilog.info(LOG_DOMAIN, TAG, '页面加载成功');
    });
  }

  onDestroy(): void {
    hilog.info(LOG_DOMAIN, TAG, 'onDestroy');
  }
}
