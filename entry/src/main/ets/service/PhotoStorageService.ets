import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const TAG: string = 'PhotoStorageService';
const LOG_DOMAIN: number = 0xFF00;
const STORE_NAME: string = 'islandcam_photos';
const KEY_PHOTO_LIST: string = 'photo_list';

/**
 * 照片列表持久化存储服务
 * 
 * 使用 preferences 存储照片 URI 列表，实现应用重启后仍可显示历史照片
 */
export class PhotoStorageService {
  private context: common.UIAbilityContext;
  private store: preferences.Preferences | null = null;

  constructor(context: common.UIAbilityContext) {
    this.context = context;
  }

  /**
   * 初始化存储
   */
  async init(): Promise<void> {
    try {
      this.store = await preferences.getPreferences(this.context, STORE_NAME);
      hilog.info(LOG_DOMAIN, TAG, '照片存储服务初始化成功');
    } catch (err) {
      hilog.error(LOG_DOMAIN, TAG, `照片存储服务初始化失败: ${JSON.stringify(err)}`);
    }
  }

  /**
   * 加载照片列表
   * 
   * @returns 照片 URI 列表
   */
  async loadPhotoList(): Promise<string[]> {
    if (!this.store) {
      hilog.warn(LOG_DOMAIN, TAG, '存储未初始化');
      return [];
    }

    try {
      const jsonStr: string = await this.store.get(KEY_PHOTO_LIST, '') as string;
      if (jsonStr.length === 0) {
        hilog.info(LOG_DOMAIN, TAG, '没有保存的照片');
        return [];
      }

      const photos: string[] = JSON.parse(jsonStr) as string[];
      hilog.info(LOG_DOMAIN, TAG, `加载照片列表成功，共 ${photos.length} 张`);
      return photos;
    } catch (err) {
      hilog.error(LOG_DOMAIN, TAG, `加载照片列表失败: ${JSON.stringify(err)}`);
      return [];
    }
  }

  /**
   * 保存照片列表
   * 
   * @param photos 照片 URI 列表
   */
  async savePhotoList(photos: string[]): Promise<void> {
    if (!this.store) {
      hilog.warn(LOG_DOMAIN, TAG, '存储未初始化');
      return;
    }

    try {
      // 只保存最近 30 张照片
      const toSave: string[] = photos.slice(0, 30);
      const jsonStr: string = JSON.stringify(toSave);
      
      await this.store.put(KEY_PHOTO_LIST, jsonStr);
      await this.store.flush();
      
      hilog.info(LOG_DOMAIN, TAG, `保存照片列表成功，共 ${toSave.length} 张`);
    } catch (err) {
      hilog.error(LOG_DOMAIN, TAG, `保存照片列表失败: ${JSON.stringify(err)}`);
    }
  }

  /**
   * 清空照片列表
   */
  async clearPhotoList(): Promise<void> {
    if (!this.store) {
      return;
    }

    try {
      await this.store.delete(KEY_PHOTO_LIST);
      await this.store.flush();
      hilog.info(LOG_DOMAIN, TAG, '照片列表已清空');
    } catch (err) {
      hilog.error(LOG_DOMAIN, TAG, `清空照片列表失败: ${JSON.stringify(err)}`);
    }
  }
}
