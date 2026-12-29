package main

import (
	"context"
	"time"
)

// A single worker waits after completion, never queues timer ticks.
func monitor(ctx context.Context, interval, limit time.Duration, check func(context.Context) Reading, publish func(Reading, bool)) {
	monitorChanges(ctx, interval, limit, check, publish, nil)
}
func delay(interval time.Duration, streak int) time.Duration {
	if streak > 0 && streak < 4 {
		return min(interval, 15*time.Second<<(streak-1))
	}
	return interval
}
func monitorChanges(ctx context.Context, interval, limit time.Duration, check func(context.Context) Reading, publish func(Reading, bool), changes <-chan struct{}) {
	streak := 0
	restart := true
	for ctx.Err() == nil {
		child, cancel := context.WithTimeout(ctx, limit)
		r := check(child)
		valid := child.Err() == nil
		cancel()
		if ctx.Err() != nil {
			return
		}
		if valid {
			if r.Web == 2 {
				streak = 0
			} else {
				streak = min(4, streak+1)
			}
			publish(r, restart)
			restart = false
		} else {
			restart = true
		}
		select {
		case <-ctx.Done():
			return
		case <-changes:
			// One pending resample, with a floor during address churn.
			select {
			case <-ctx.Done():
				return
			case <-time.After(2 * time.Second):
			}
			select {
			case <-changes:
			default:
			}
		case <-time.After(delay(interval, streak)):
		}
	}
}
