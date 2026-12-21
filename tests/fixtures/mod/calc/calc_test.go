package calc

import "testing"

func TestAdd(t *testing.T) {
	if Add(1, 2) != 3 {
		t.Fatal("want 3")
	}
}

func TestDiv(t *testing.T) {
	t.Run("whole number", func(t *testing.T) {
		if Div(4, 2) != 2 {
			t.Error("want 2 {")
		}
	})
	t.Run(`by one`, func(t *testing.T) {
		t.Run("nested", func(t *testing.T) {})
	})
}

func TestTable(t *testing.T) {
	tests := []struct {
		name string
		a, b int
		want int
	}{
		{name: "small", a: 1, b: 1, want: 2},
		{
			name: "big one",
			a:    100,
			b:    200,
			want: 300,
		},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			if got := Add(tt.a, tt.b); got != tt.want {
				t.Errorf("got %d", got)
			}
		})
	}
}

/* func TestCommented(t *testing.T) { */

func Testhelper() int { return 1 }

func BenchmarkAdd(b *testing.B) {
	for i := 0; i < b.N; i++ {
		Add(1, 2)
	}
}

func ExampleAdd() {
	// Output:
}
