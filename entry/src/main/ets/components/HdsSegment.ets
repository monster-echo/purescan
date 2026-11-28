/**
 * HDS 分段器（设计文档 5.2 · 3）：
 *  34px 高，999px 圆角浅灰轨道 + 白色滑块 + 0 1px 3px 微阴影，滑块用弹簧曲线平移。
 *
 * 用 onAreaChange 实测轨道宽度来算滑块位置，避免依赖 calc() 百分比。
 */
@ComponentV2
export struct HdsSegment {
  @Param items: string[] = [];
  @Param selectedIndex: number = 0;
  @Param onSelect: (index: number) => void = () => {};

  @Local trackWidth: number = 0;
  private readonly THUMB_INSET: number = 2;

  private itemWidth(): number {
    if (this.trackWidth <= 0 || this.items.length === 0) return 0;
    return (this.trackWidth - this.THUMB_INSET * 2) / this.items.length;
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      // 滑块
      Column()
        .width(Math.max(0, this.itemWidth()))
        .height(30)
        .borderRadius(15)
        .backgroundColor($r('app.color.seg_thumb'))
        .shadow({ radius: 3, color: 'rgba(0, 0, 0, 0.08)', offsetX: 0, offsetY: 1 })
        .position({ x: this.THUMB_INSET + this.selectedIndex * this.itemWidth(), y: this.THUMB_INSET })
        .animation({ duration: 260, curve: Curve.Friction })

      Row() {
        ForEach(this.items, (item: string, index: number) => {
          Text(item)
            .layoutWeight(1)
            .height(30)
            .fontSize(13)
            .fontWeight(index === this.selectedIndex ? FontWeight.Medium : FontWeight.Normal)
            .fontColor(index === this.selectedIndex
              ? $r('app.color.text_primary') : $r('app.color.text_secondary'))
            .textAlign(TextAlign.Center)
            .onClick(() => this.onSelect(index))
        }, (item: string, index: number) => `${index}_${item}`)
      }
      .width('100%')
      .height(30)
      .padding({ left: this.THUMB_INSET, right: this.THUMB_INSET })
    }
    .width('100%')
    .height(34)
    .padding(this.THUMB_INSET)
    .borderRadius(17)
    .backgroundColor($r('app.color.seg_track'))
    .onAreaChange((_oldValue: Area, newValue: Area) => {
      const width = Number(newValue.width);
      if (width > 0 && width !== this.trackWidth) {
        this.trackWidth = width;
      }
    })
  }
}
