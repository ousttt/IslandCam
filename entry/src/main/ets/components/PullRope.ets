import { sensor } from '@kit.SensorServiceKit';
import { display } from '@kit.ArkUI';

/**
 * 绳子节点接口
 */
interface RopeNode {
  x: number;
  y: number;
  scale: number;
}

/**
 * 3D 拉绳效果组件
 * - 连接屏幕右上角和灵动岛
 * - 下拉时一起拉出
 * - 弹性动画效果
 * - 随手机摆动而摆动
 */
@Component
export struct PullRope {
  @Prop dragProgress: number = 0;
  @Prop islandY: number = 12;
  @Prop islandWidth: number = 126;
  @State private ropeSwing: number = 0;
  
  private screenWidth: number = 390;
  private screenHeight: number = 844;
  
  aboutToAppear(): void {
    try {
      const info = display.getDefaultDisplaySync();
      this.screenWidth = info.width;
      this.screenHeight = info.height;
    } catch (_e) {}
    
    this.subscribeAccelerometer();
  }
  
  aboutToDisappear(): void {
    this.unsubscribeAccelerometer();
  }
  
  // 订阅加速度传感器
  private subscribeAccelerometer(): void {
    try {
      sensor.on(sensor.SensorId.ACCELEROMETER, (data: sensor.AccelerometerResponse) => {
        // 使用 X 轴加速度来模拟绳子摆动
        const swingForce = data.x * 2;
        this.ropeSwing = Math.max(-20, Math.min(20, swingForce));
      }, { interval: 100000000 });
    } catch (_e) {
      // 传感器不可用，忽略
    }
  }
  
  private unsubscribeAccelerometer(): void {
    try {
      sensor.off(sensor.SensorId.ACCELEROMETER);
    } catch (_e) {}
  }
  
  // 计算绳子起点（屏幕右上角）
  private getStartX(): number {
    return this.screenWidth - 20;
  }
  
  private getStartY(): number {
    return 50;
  }
  
  // 计算绳子终点（灵动岛右侧）
  private getEndX(): number {
    const islandCenterX = this.screenWidth / 2;
    return islandCenterX + this.islandWidth / 2 - 10;
  }
  
  private getEndY(): number {
    return this.islandY + 15;
  }
  
  // 生成绳子节点
  private getRopeNodes(): RopeNode[] {
    const nodes: RopeNode[] = [];
    const startX = this.getStartX();
    const startY = this.getStartY();
    const endX = this.getEndX();
    const endY = this.getEndY();
    
    const segments = 12;
    for (let i = 0; i <= segments; i++) {
      const t = i / segments;
      
      // 基础线性插值
      let x = startX + (endX - startX) * t;
      let y = startY + (endY - startY) * t;
      
      // 添加弧度效果（绳子中间下垂）
      const sagAmount = 30 * this.dragProgress;
      const sag = Math.sin(t * Math.PI) * sagAmount;
      y += sag;
      
      // 添加摆动
      const swingOffset = Math.sin(t * Math.PI) * this.ropeSwing * (1 - t * 0.5);
      x += swingOffset;
      
      // 节点大小（中间大，两端小）
      const scale = 0.6 + Math.sin(t * Math.PI) * 0.4;
      
      nodes.push({ x, y, scale });
    }
    
    return nodes;
  }
  
  build() {
    Stack() {
      if (this.dragProgress > 0.05) {
        Column() {
          // 绘制绳子
          Stack() {
            // 绳子阴影层
            ForEach(this.getRopeNodes(), (node: RopeNode, index: number) => {
              Column()
                .width(8 * node.scale)
                .height(8 * node.scale)
                .backgroundColor('rgba(139,90,43,0.3)')
                .borderRadius(4 * node.scale)
                .position({ x: node.x + 2, y: node.y + 2 })
            })
            
            // 绳子主体
            ForEach(this.getRopeNodes(), (node: RopeNode, index: number) => {
              Column()
                .width(6 * node.scale)
                .height(6 * node.scale)
                .backgroundColor('#8B5A2B')
                .borderRadius(3 * node.scale)
                .position({ x: node.x, y: node.y })
                .shadow({
                  radius: 3 * node.scale,
                  color: 'rgba(0,0,0,0.4)',
                  offsetX: 1,
                  offsetY: 1
                })
            })
          }
          .width('100%')
          .height('100%')
        }
        .width('100%')
        .height('100%')
        .hitTestBehavior(HitTestMode.None)
        .opacity(Math.min(1, this.dragProgress * 1.5))
        .animation({ duration: 50, curve: Curve.Linear })
      }
    }
    .width('100%')
    .height('100%')
    .hitTestBehavior(HitTestMode.None)
  }
}
