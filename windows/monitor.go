package main

import (
	"context"
	"time"
)

// A single worker waits after completion, never queues timer ticks.
func monitor(ctx context.Context, interval, limit time.Duration, check func(context.Context) Reading, publish func(Reading, bool)) {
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
			publish(r, restart)
			restart = false
		} else {
			restart = true
		}
		select {
		case <-ctx.Done():
			return
		case <-time.After(interval):
		}
	}
}
