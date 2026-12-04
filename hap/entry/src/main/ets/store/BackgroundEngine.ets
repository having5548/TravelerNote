// SPDX-FileCopyrightText: 2026 having5548
// SPDX-License-Identifier: GPL-3.0-or-later

import workScheduler from '@ohos.resourceschedule.workScheduler';
import { common } from '@kit.AbilityKit';
import { Prefs } from './AccountStore';

/**
 * 定时签到的后台调度。对应 Android 版的定时签到调度入口（简报中 store/BackgroundEngine.kt
 * 的 WorkManager 角色；Android 工程里 BackgroundEngine.kt 实际是 UI 背景图引擎，
 * WorkManager 定时任务在鸿蒙侧由本文件的 workScheduler 承担）。
 *
 * 使用 workScheduler（延迟调度，系统在满足条件时拉起 ability）：
 * - schedule() 注册一个 24 小时周期的工作项；
 * - cancel() 取消它。
 *
 * 【回调接线说明】workScheduler 的工作到期后会拉起在 module.json5 里注册的
 * extensionAbility（WorkSchedulerExtensionAbility），需要在：
 * 1. module.json5 声明 extensionAbilities，type 为 workScheduler；
 * 2. 实现 WorkSchedulerExtensionAbility 的 onWorkStart(workInfo)：读取
 *    workInfo.parameters 里的参数（见 PARAM_* 常量），构造 AccountStore / CookieStore，
 *    逐账号调用签到流程（注意：只能执行原神「有奖签到」的自动签到；
 *    米游社社区/论坛签到只能由用户在 UI 手动点击触发，自动流程只允许查询社区今日状态），
 *    完成后调用 workScheduler.stopWork(workInfo)；
 * 3. UI 层在 EntryAbility.onCreate 里调 BackgroundEngine.initialize(this.context)。
 * 本文件按简报只承担调度器本身；扩展 ability 属于 UI/工程配置层，不在移植 boundary 内。
 */
export class BackgroundEngine {
  static readonly WORK_ID = 20260101;

  /** 传给扩展 ability 的参数键。 */
  static readonly PARAM_ACTION = 'action';
  static readonly PARAM_ACTION_SIGN = 'auto_sign';

  private static appContext: common.Context | null = null;

  /** UI 层在 EntryAbility 调 BackgroundEngine.initialize(this.context)。 */
  static initialize(context: common.Context): void {
    BackgroundEngine.appContext = context.getApplicationContext() as common.Context;
  }

  private static workInfo(): workScheduler.WorkInfo {
    let params: Record<string, string | number | boolean> = { 'action': BackgroundEngine.PARAM_ACTION_SIGN };
    let info: workScheduler.WorkInfo = {
      workId: BackgroundEngine.WORK_ID,
      bundleName: 'com.traveler.miyou',
      abilityName: 'WorkSchedulerExtension',
      parameters: params,
      isRepeat: true,
      isPersisted: true,
      repeatCycleTime: 24 * 3600 * 1000
    };
    return info;
  }

  /** 注册每日定时签到。返回是否注册成功（重复注册抛业务错误 401）。 */
  static schedule(): boolean {
    try {
      workScheduler.startWork(BackgroundEngine.workInfo());
      return true;
    } catch (e) {
      // 已注册（401）或其他系统错误：对调用方只表现为"未变化"
      return false;
    }
  }

  /** 取消每日定时签到。 */
  static cancel(): boolean {
    try {
      workScheduler.stopWork(BackgroundEngine.workInfo());
      return true;
    } catch (e) {
      return false;
    }
  }

  /** 查询当前是否已注册（注册状态由系统持有，无法直接查询，用本地标记近似）。 */
  static isScheduled(context: common.Context): boolean {
    // workScheduler 不提供查询接口：注册/取消时同步写一个标记，UI 展示用
    let ctx = context.getApplicationContext() as common.Context;
    try {
      let p = Prefs.get(ctx, 'background');
      return Prefs.getBool(p, 'sign_scheduled', false);
    } catch (e) {
      return false;
    }
  }
}
