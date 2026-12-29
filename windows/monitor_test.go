package main

import (
	"context"
	"sync/atomic"
	"testing"
	"time"
)

func TestIncidents(t *testing.T) {
	at := time.Now().UTC()
	rows := update(nil, Reading{At: at}, true)
	rows = update(rows, Reading{At: at.Add(time.Minute)}, false)
	rows = update(rows, Reading{At: at.Add(2 * time.Minute), Web: 2}, false)
	if len(rows) != 2 || !rows[0].Recovery || !rows[1].Since.Equal(at) {
		t.Fatal(rows)
	}
	rows = update(rows, Reading{At: at.Add(6 * time.Minute)}, false)
	rows = update(rows, Reading{At: at.Add(7 * time.Minute), Web: 2}, true)
	if rows[0].Recovery || !rows[1].Gap || !rows[3].Gap {
		t.Fatal(rows)
	}
}
func TestLoop(t *testing.T) {
	ctx, stop := context.WithTimeout(context.Background(), time.Second)
	defer stop()
	var active, calls atomic.Int32
	var starts []bool
	monitor(ctx, time.Millisecond, 20*time.Millisecond, func(c context.Context) Reading {
		if active.Add(1) != 1 {
			t.Error("overlap")
		}
		defer active.Add(-1)
		switch calls.Add(1) {
		case 2:
			<-c.Done()
		case 5:
			stop()
		}
		return Reading{}
	}, func(r Reading, restart bool) { starts = append(starts, restart) })
	if calls.Load() != 5 || len(starts) != 3 || !starts[0] || !starts[1] || starts[2] {
		t.Fatal(starts)
	}
}
func TestBackoff(t *testing.T) {
	for i, w := range []time.Duration{60, 15, 30, 60, 60} {
		if delay(time.Minute, i) != w*time.Second {
			t.Fatal(i)
		}
	}
}
